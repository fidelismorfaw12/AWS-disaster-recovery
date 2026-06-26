variable "environment" {
  description = "Environment name"
  type        = string
}

variable "bucket_name" {
  description = "Globally unique S3 bucket name"
  type        = string
}

variable "enable_crr" {
  description = "Enable Cross-Region Replication (only on primary bucket)"
  type        = bool
  default     = false
}

variable "destination_bucket_arn" {
  description = "ARN of the DR region bucket (for CRR)"
  type        = string
  default     = ""
}

variable "app_role_arn" {
  description = "IAM role ARN that needs access to the bucket"
  type        = string
  default     = ""
}

variable "enable_cors" {
  description = "Enable CORS configuration"
  type        = bool
  default     = true
}

variable "cors_allowed_origins" {
  description = "List of allowed CORS origins"
  type        = list(string)
  default     = ["*"]
}

variable "tags" {
  description = "Common tags"
  type        = map(string)
  default     = {}
}
