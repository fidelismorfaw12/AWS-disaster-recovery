#######################################################################################################################
# GLOBAL RESOURCES - Route 53 Failover Configuration
# This is the brain of the DR setup. It monitors both regions' ALB health and
# automatically shifts DNS traffic to the DR region when the primary fails.
#
# Run this AFTER both environments (primary and dr) are deployed.
# It references ALB DNS names and zone IDs from each region's outputs.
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
  #   bucket         = "your-tfstate-bucket-us-east-1"
  #   key            = "global/route53/terraform.tfstate"
  #   region         = "us-east-1"
  #   dynamodb_table = "terraform-locks"
  #   encrypt        = true
  # }
}

provider "aws" {
  region = "us-east-1"

  default_tags {
    tags = {
      Project   = "aws-disaster-recovery"
      ManagedBy = "terraform"
      Layer     = "global-dns"
    }
  }
}

locals {
  common_tags = {
    Project   = "aws-disaster-recovery"
    ManagedBy = "terraform"
    Layer     = "global-dns"
  }
}

# ============================================================
# Route 53 Failover Configuration
# ============================================================
module "route53_failover" {
  source = "../../modules/route53"

  environment            = "global"
  hosted_zone_id         = var.hosted_zone_id
  record_name            = var.record_name
  primary_alb_dns        = var.primary_alb_dns
  primary_alb_zone_id    = var.primary_alb_zone_id
  secondary_alb_dns      = var.secondary_alb_dns
  secondary_alb_zone_id  = var.secondary_alb_zone_id
  alarm_notification_arn = var.alarm_notification_arn
  tags                   = local.common_tags
}
