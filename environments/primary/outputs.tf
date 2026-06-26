#######################################################################################################################
# PRIMARY REGION - Outputs
#######################################################################################################################

output "vpc_id" {
  description = "Primary VPC ID"
  value       = module.vpc.vpc_id
}

output "alb_dns_name" {
  description = "Primary ALB DNS name (used by Route 53)"
  value       = module.alb.alb_dns_name
}

output "alb_zone_id" {
  description = "Primary ALB zone ID (used by Route 53)"
  value       = module.alb.alb_zone_id
}

output "aurora_global_cluster_id" {
  description = "Aurora Global Cluster ID (needed by DR environment)"
  value       = module.aurora.global_cluster_id
}

output "aurora_primary_endpoint" {
  description = "Primary Aurora writer endpoint"
  value       = module.aurora.primary_cluster_endpoint
  sensitive   = true
}

output "aurora_primary_reader_endpoint" {
  description = "Primary Aurora reader endpoint"
  value       = module.aurora.primary_cluster_reader_endpoint
  sensitive   = true
}

output "s3_bucket_arn" {
  description = "Primary S3 bucket ARN"
  value       = module.s3.bucket_arn
}

output "asg_name" {
  description = "Primary ASG name"
  value       = module.asg.asg_name
}

output "sns_topic_arn" {
  description = "SNS topic for alerts"
  value       = module.cloudwatch.sns_topic_arn
}

output "backup_vault_arn" {
  description = "Primary backup vault ARN"
  value       = module.backup.backup_vault_arn
}

output "backup_vault_name" {
  description = "Primary backup vault name"
  value       = module.backup.backup_vault_name
}

output "dashboard_url" {
  description = "CloudWatch dashboard URL"
  value       = module.cloudwatch.dashboard_url
}
