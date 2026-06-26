#######################################################################################################################
# PRIMARY REGION (us-east-1) - Full Production Stack
# This region serves 100% of traffic under normal conditions.
# Aurora Global Database primary lives here; S3 CRR source lives here.
#######################################################################################################################

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Use S3 backend with DynamoDB locking for state management (production-grade)
  # Uncomment and configure after creating the bootstrap bucket/table
  # backend "s3" {
  #   bucket         = "your-tfstate-bucket-us-east-1"
  #   key            = "primary/terraform.tfstate"
  #   region         = "us-east-1"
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

# Provider for the DR region (used for cross-region references like S3 CRR destination)
provider "aws" {
  alias  = "dr"
  region = var.dr_region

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

  # User data for EC2 instances - installs and starts the web app
  user_data = templatefile("${path.module}/templates/user_data.sh.tpl", {
    region      = var.aws_region
    environment = var.environment
    db_host     = module.aurora.primary_cluster_endpoint
    db_name     = var.db_name
    s3_bucket   = module.s3.bucket_id
    app_port    = 8080
  })
}

# ============================================================
# VPC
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
# S3 Bucket (Source for CRR)
# Note: S3 access is granted via the ASG module's IAM role policy,
# not via a bucket policy. This breaks a circular dependency
# (ASG role needs S3 ARN, S3 bucket policy would need ASG role ARN).
# ============================================================
module "s3" {
  source = "../../modules/s3"

  environment            = var.environment
  bucket_name            = var.app_bucket_name
  enable_crr             = true
  destination_bucket_arn = "arn:aws:s3:::${var.dr_app_bucket_name}"
  app_role_arn           = ""
  tags                   = local.common_tags
}

# ============================================================
# Aurora Global Database - PRIMARY
# ============================================================
module "aurora" {
  source = "../../modules/aurora"

  environment             = var.environment
  is_primary              = true
  database_name           = var.db_name
  primary_instance_class  = var.db_instance_class
  private_data_subnet_ids = module.vpc.private_data_subnet_ids
  db_sg_id                = module.security_groups.database_sg_id
  backup_retention_period = var.backup_retention_period
  deletion_protection     = var.deletion_protection
  tags                    = local.common_tags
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
# ASG (Full size in primary)
# Depends on: VPC, SG, ALB, S3 (for app role policy), Aurora (for user_data endpoint)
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
  min_size               = 3
  max_size               = 10
  desired_capacity       = 3
  user_data              = local.user_data
  app_bucket_arn         = module.s3.bucket_arn
  dr_app_bucket_arn      = "arn:aws:s3:::${var.dr_app_bucket_name}"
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
  db_cluster_id           = module.aurora.primary_cluster_id
  tags                    = local.common_tags
}

# ============================================================
# AWS Backup
# ============================================================
module "backup" {
  source = "../../modules/backup"

  environment             = var.environment
  dr_backup_vault_arn     = "" # Will be set after DR region is provisioned
  use_tag_based_selection = true
  tags                    = local.common_tags
}

# ============================================================
# Data sources
# ============================================================
data "aws_caller_identity" "current" {}

data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}
