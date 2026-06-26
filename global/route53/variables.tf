#######################################################################################################################
# GLOBAL ROUTE 53 - Variables
#######################################################################################################################

variable "hosted_zone_id" {
  description = "Route 53 hosted zone ID for your domain (must already exist)"
  type        = string
}

variable "record_name" {
  description = "DNS record name to create with failover (e.g., app.example.com)"
  type        = string
}

variable "primary_alb_dns" {
  description = "Primary ALB DNS name (from primary region output)"
  type        = string
}

variable "primary_alb_zone_id" {
  description = "Primary ALB zone ID (from primary region output)"
  type        = string
}

variable "secondary_alb_dns" {
  description = "DR ALB DNS name (from DR region output)"
  type        = string
}

variable "secondary_alb_zone_id" {
  description = "DR ALB zone ID (from DR region output)"
  type        = string
}

variable "alarm_notification_arn" {
  description = "SNS topic ARN for failover notifications (optional)"
  type        = string
  default     = ""
}
