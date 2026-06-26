variable "environment" {
  description = "Environment name"
  type        = string
}

variable "hosted_zone_id" {
  description = "Route 53 hosted zone ID for the domain"
  type        = string
}

variable "record_name" {
  description = "DNS record name (e.g., app.example.com)"
  type        = string
}

variable "primary_alb_dns" {
  description = "DNS name of the primary ALB"
  type        = string
}

variable "primary_alb_zone_id" {
  description = "Route 53 zone ID of the primary ALB"
  type        = string
}

variable "secondary_alb_dns" {
  description = "DNS name of the secondary (DR) ALB"
  type        = string
}

variable "secondary_alb_zone_id" {
  description = "Route 53 zone ID of the secondary (DR) ALB"
  type        = string
}

variable "alarm_notification_arn" {
  description = "SNS topic ARN for alarm notifications"
  type        = string
  default     = ""
}

variable "tags" {
  description = "Common tags"
  type        = map(string)
  default     = {}
}
