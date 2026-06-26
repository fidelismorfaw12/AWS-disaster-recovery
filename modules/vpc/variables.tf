#######################################################################################################################
# VPC Module Variables
#######################################################################################################################

variable "environment" {
  description = "Environment name (primary, dr, prod, staging)"
  type        = string
}

variable "cidr_block" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "availability_zones" {
  description = "List of availability zones to use"
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b", "us-east-1c"]
}

variable "subnet_newbits" {
  description = "Number of new bits for subnet CIDR calculation (8 = /24 subnets)"
  type        = number
  default     = 8
}

variable "tags" {
  description = "Common tags applied to all resources"
  type        = map(string)
  default     = {}
}
