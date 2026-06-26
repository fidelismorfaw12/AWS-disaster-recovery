output "failover_automation_role_arn" {
  description = "ARN of the failover automation IAM role"
  value       = aws_iam_role.failover_automation.arn
}
