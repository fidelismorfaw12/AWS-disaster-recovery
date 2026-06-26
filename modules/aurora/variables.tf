variable "environment" {
  description = "Environment name"
  type        = string
}

variable "is_primary" {
  description = "Whether this module instance creates the primary global cluster"
  type        = bool
  default     = false
}

variable "is_secondary" {
  description = "Whether this module instance creates the secondary cluster"
  type        = bool
  default     = false
}

variable "global_cluster_id" {
  description = "ID of the global cluster (only needed when is_secondary=true)"
  type        = string
  default     = ""
}

variable "engine" {
  description = "Aurora engine"
  type        = string
  default     = "aurora-mysql"
}

variable "engine_version" {
  description = "Aurora engine version"
  type        = string
  default     = "8.0.mysql_aurora.3.05.2"
}

variable "database_name" {
  description = "Database name (only set when creating global cluster)"
  type        = string
  default     = "appdb"
}

variable "primary_instance_class" {
  description = "Instance class for primary region"
  type        = string
  default     = "db.r6g.large"
}

variable "secondary_instance_class" {
  description = "Instance class for DR region (smaller to save cost)"
  type        = string
  default     = "db.r6g.small"
}

variable "secondary_instance_count" {
  description = "Number of instances in DR region (1 = pilot light)"
  type        = number
  default     = 1
}

variable "backup_retention_period" {
  description = "Automated backup retention in days"
  type        = number
  default     = 14
}

variable "deletion_protection" {
  description = "Enable deletion protection (recommended for production)"
  type        = bool
  default     = true
}

variable "private_data_subnet_ids" {
  description = "Private data subnet IDs"
  type        = list(string)
}

variable "db_sg_id" {
  description = "Security group ID for database"
  type        = string
}

variable "tags" {
  description = "Common tags"
  type        = map(string)
  default     = {}
}
