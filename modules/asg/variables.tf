variable "environment" {
  description = "Environment name (primary or dr)"
  type        = string
}

variable "ami_id" {
  description = "AMI ID for app instances (use Packer-built AMI)"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.medium"
}

variable "key_name" {
  description = "SSH key pair name"
  type        = string
  default     = ""
}

variable "private_app_subnet_ids" {
  description = "Private app subnet IDs"
  type        = list(string)
}

variable "app_sg_id" {
  description = "App security group ID"
  type        = string
}

variable "target_group_arn" {
  description = "ALB target group ARN"
  type        = string
}

variable "min_size" {
  description = "Minimum ASG size"
  type        = number
}

variable "max_size" {
  description = "Maximum ASG size"
  type        = number
}

variable "desired_capacity" {
  description = "Desired ASG capacity (small in DR for warm standby)"
  type        = number
}

variable "user_data" {
  description = "User data script for EC2 instances"
  type        = string
  default     = ""
}

variable "app_bucket_arn" {
  description = "S3 bucket ARN in this region"
  type        = string
}

variable "dr_app_bucket_arn" {
  description = "S3 bucket ARN in DR region (for cross-region reads)"
  type        = string
  default     = ""
}

variable "tags" {
  description = "Common tags"
  type        = map(string)
  default     = {}
}
