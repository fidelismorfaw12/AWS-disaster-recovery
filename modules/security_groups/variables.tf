variable "environment" {
  description = "Environment name"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID where security groups will be created"
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block of the VPC (for SSH access rules)"
  type        = string
}

variable "allow_cross_region_db" {
  description = "Whether to allow cross-region database traffic (for Aurora Global DB)"
  type        = bool
  default     = false
}

variable "cross_region_cidrs" {
  description = "List of CIDR blocks from the peer region (for Aurora Global DB replication)"
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Common tags"
  type        = map(string)
  default     = {}
}
