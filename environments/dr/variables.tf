#######################################################################################################################
# DR REGION - Variables
#######################################################################################################################

variable "aws_region" {
  description = "AWS region for DR environment"
  type        = string
  default     = "eu-west-1"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "dr"
}

variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
  default     = "10.1.0.0/16" # Different from primary (10.0.0.0/16) in case of peering
}

variable "availability_zones" {
  description = "AZs to use"
  type        = list(string)
  default     = ["eu-west-1a", "eu-west-1b", "eu-west-1c"]
}

variable "global_cluster_id" {
  description = "Aurora Global Cluster ID from primary region (REQUIRED)"
  type        = string
}

variable "app_ami_id" {
  description = "AMI ID for app instances (use Packer-built AMI). Empty = use latest Amazon Linux 2023"
  type        = string
  default     = ""
}

variable "app_instance_type" {
  description = "EC2 instance type (DR uses smaller instances for cost savings)"
  type        = string
  default     = "t3.small"
}

variable "key_name" {
  description = "SSH key pair name"
  type        = string
  default     = ""
}

variable "db_name" {
  description = "Aurora database name (must match primary)"
  type        = string
  default     = "appdb"
}

variable "db_instance_class" {
  description = "Aurora instance class for DR (smaller to save cost)"
  type        = string
  default     = "db.r6g.small"
}

variable "backup_retention_period" {
  description = "Automated backup retention (days)"
  type        = number
  default     = 14
}

variable "deletion_protection" {
  description = "Enable deletion protection"
  type        = bool
  default     = true
}

variable "app_bucket_name" {
  description = "S3 bucket name for app assets (DR region)"
  type        = string
  default     = "dr-demo-app-dr-eu-west-1-CHANGEME"
}

variable "alert_email" {
  description = "Email address for alarm notifications"
  type        = string
  default     = ""
}
