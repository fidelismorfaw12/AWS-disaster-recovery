#######################################################################################################################
# PRIMARY REGION - Variables
#######################################################################################################################

variable "aws_region" {
  description = "AWS region for primary environment"
  type        = string
  default     = "us-east-1"
}

variable "dr_region" {
  description = "DR region (used for cross-region references)"
  type        = string
  default     = "eu-west-1"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "primary"
}

variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
  default     = "10.0.0.0/16"
}

variable "availability_zones" {
  description = "AZs to use"
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b", "us-east-1c"]
}

variable "app_ami_id" {
  description = "AMI ID for app instances (use Packer-built AMI). Empty = use latest Amazon Linux 2023"
  type        = string
  default     = ""
}

variable "app_instance_type" {
  description = "EC2 instance type for app"
  type        = string
  default     = "t3.medium"
}

variable "key_name" {
  description = "SSH key pair name (empty = no SSH key)"
  type        = string
  default     = ""
}

variable "db_name" {
  description = "Aurora database name"
  type        = string
  default     = "appdb"
}

variable "db_instance_class" {
  description = "Aurora instance class for primary"
  type        = string
  default     = "db.r6g.large"
}

variable "backup_retention_period" {
  description = "Automated backup retention (days)"
  type        = number
  default     = 14
}

variable "deletion_protection" {
  description = "Enable deletion protection on RDS/ALB (production)"
  type        = bool
  default     = true
}

variable "app_bucket_name" {
  description = "S3 bucket name for app assets (primary region)"
  type        = string
  default     = "dr-demo-app-primary-us-east-1-CHANGEME"
}

variable "dr_app_bucket_name" {
  description = "S3 bucket name for app assets (DR region) - needed for CRR destination ARN"
  type        = string
  default     = "dr-demo-app-dr-eu-west-1-CHANGEME"
}

variable "alert_email" {
  description = "Email address for CloudWatch alarm notifications"
  type        = string
  default     = ""
}
