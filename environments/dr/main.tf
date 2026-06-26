#######################################################################################################################
# DR REGION (eu-west-1) - Warm Standby
# Scaled-down but fully functional copy of production.
# - Aurora secondary cluster: 1 small instance (replicates from primary, <1s lag)
# - ASG: 1 instance running (vs 3 in primary), scales to 3 on failover
# - S3 bucket: receives CRR from primary
# - ALB, CloudWatch, Backup: all running and ready
#######################################################################################################################

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # backend "s3" {
  #   bucket         = "your-tfstate-bucket-eu-west-1"
  #   key            = "dr/terraform.tfstate"
  #   region         = "eu-west-1"
  #   dynamodb_table = "terraform-locks"
  #   encrypt        = true
  # }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.common_tags
  }
}

locals {
  common_tags = {
    Project     = "aws-disaster-recovery"
    Environment = var.environment
    Strategy    = "warm-standby"
    ManagedBy   = "terraform"
    Owner       = "platform-team"
  }

  # User data for DR instances - same app, but reading from DR DB endpoint when promoted
  user_data = templatefile("${path.module}/templates/user_data.sh.tpl", {
    region      = var.aws_region
    environment = var.environment
    db_host     = module.aurora.secondary_cluster_endpoint
    db_name     = var.db_name
    s3_bucket   = module.s3.bucket_id
    app_port    = 8080
  })
}

# ============================================================
# VPC (DR region)
# ============================================================
module "vpc" {
  source = "../../modules/vpc"

  environment        = var.environment
  cidr_block         = var.vpc_cidr
  availability_zones = var.availability_zones
  tags               = local.common_tags
}

# ============================================================
# Security Groups
# ============================================================
module "security_groups" {
  source = "../../modules/security_groups"

  environment = var.environment
  vpc_id      = module.vpc.vpc_id
  vpc_cidr    = module.vpc.vpc_cidr_block
  tags        = local.common_tags
}

# ============================================================
# S3 Bucket (CRR destination - no replication rule here)
# ============================================================
module "s3" {
  source = "../../modules/s3"

  environment  = var.environment
  bucket_name  = var.app_bucket_name
  enable_crr   = false # DR bucket doesn't replicate - it's the destination
  app_role_arn = ""
  tags         = local.common_tags
}

# ============================================================
# Aurora Global Database - SECONDARY (1 small instance = pilot light for DB)
# ============================================================
module "aurora" {
  source = "../../modules/aurora"

  environment              = var.environment
  is_secondary             = true
  global_cluster_id        = var.global_cluster_id
  database_name            = var.db_name
  secondary_instance_class = var.db_instance_class
  secondary_instance_count = 1 # Pilot light: only 1 instance
  private_data_subnet_ids  = module.vpc.private_data_subnet_ids
  db_sg_id                 = module.security_groups.database_sg_id
  backup_retention_period  = var.backup_retention_period
  deletion_protection      = var.deletion_protection
  tags                     = local.common_tags
}

# ============================================================
# ALB
# ============================================================
module "alb" {
  source = "../../modules/alb"

  environment                = var.environment
  vpc_id                     = module.vpc.vpc_id
  public_subnet_ids          = module.vpc.public_subnet_ids
  alb_sg_id                  = module.security_groups.alb_sg_id
  enable_deletion_protection = var.deletion_protection
  access_logs_bucket         = ""
  certificate_arn            = ""
  tags                       = local.common_tags
}

# ============================================================
# ASG - WARM STANDBY: 1 instance running, can scale to 3 on failover
# ============================================================
module "asg" {
  source = "../../modules/asg"

  environment            = var.environment
  ami_id                 = var.app_ami_id
  instance_type          = var.app_instance_type
  key_name               = var.key_name
  private_app_subnet_ids = module.vpc.private_app_subnet_ids
  app_sg_id              = module.security_groups.app_sg_id
  target_group_arn       = module.alb.target_group_arn
  min_size               = 1 # Always running (warm standby)
  max_size               = 6
  desired_capacity       = 1 # Scaled down - will be scaled to 3 on failover
  user_data              = local.user_data
  app_bucket_arn         = module.s3.bucket_arn
  dr_app_bucket_arn      = "" # DR region doesn't need cross-region read access
  tags                   = local.common_tags
}

# ============================================================
# CloudWatch
# ============================================================
module "cloudwatch" {
  source = "../../modules/cloudwatch"

  environment             = var.environment
  aws_region              = var.aws_region
  alert_email             = var.alert_email
  alb_arn_suffix          = module.alb.alb_arn
  target_group_arn_suffix = module.alb.target_group_arn
  asg_name                = module.asg.asg_name
  db_cluster_id           = module.aurora.secondary_cluster_id
  tags                    = local.common_tags
}

# ============================================================
# AWS Backup (DR region also has its own backup vault)
# ============================================================
module "backup" {
  source = "../../modules/backup"

  environment             = var.environment
  use_tag_based_selection = true
  tags                    = local.common_tags
}

data "aws_caller_identity" "current" {}
