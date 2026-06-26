#######################################################################################################################
# GLOBAL IAM - Cross-region IAM roles needed for DR operations
# - Failover automation role (Lambda can assume to promote Aurora, scale ASG, etc.)
# - Cross-account DR operator role (for runbooks / break-glass access)
#######################################################################################################################

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

# Role for DR failover automation Lambda
resource "aws_iam_role" "failover_automation" {
  name = "dr-failover-automation-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })

  tags = {
    Project = "aws-disaster-recovery"
    Purpose = "failover-automation"
  }
}

# Permissions needed for automated failover:
# - Promote Aurora secondary cluster
# - Scale DR ASG up
# - Update Route 53 records (if doing manual DNS switch)
# - Send SNS notifications
resource "aws_iam_role_policy" "failover_automation" {
  name = "dr-failover-automation-policy"
  role = aws_iam_role.failover_automation.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "rds:PromoteGlobalCluster",
          "rds:DeleteGlobalCluster",
          "rds:DescribeGlobalClusters",
          "rds:DescribeDBClusters",
          "rds:ModifyDBCluster"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "autoscaling:UpdateAutoScalingGroup",
          "autoscaling:DescribeAutoScalingGroups"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "route53:ChangeResourceRecordSets",
          "route53:ListResourceRecordSets",
          "route53:GetHealthCheck"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "sns:Publish"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "*"
      }
    ]
  })
}
