variable "environment" {
  description = "Environment name"
  type        = string
}

variable "kms_key_arn" {
  description = "KMS key ARN for backup vault encryption (use default if empty)"
  type        = string
  default     = ""
}

variable "dr_backup_vault_arn" {
  description = "ARN of the DR region backup vault (for cross-region copy)"
  type        = string
  default     = ""
}

variable "resources_to_backup" {
  description = "List of ARNs of resources to back up"
  type        = list(string)
  default     = []
}

variable "use_tag_based_selection" {
  description = "Use tag-based selection (Backup=enabled) instead of explicit resource list"
  type        = bool
  default     = true
}

variable "tags" {
  description = "Common tags"
  type        = map(string)
  default     = {}
}
