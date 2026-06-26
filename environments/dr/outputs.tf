#######################################################################################################################
# DR REGION - Outputs
#######################################################################################################################

output "vpc_id" {
  description = "DR VPC ID"
  value       = module.vpc.vpc_id
}

output "alb_dns_name" {
  description = "DR ALB DNS name (used by Route 53)"
  value       = module.alb.alb_dns_name
}

output "alb_zone_id" {
  description = "DR ALB zone ID (used by Route 53)"
  value       = module.alb.alb_zone_id
}

output "aurora_secondary_endpoint" {
  description = "DR Aurora endpoint (becomes writer after promotion)"
  value       = module.aurora.secondary_cluster_endpoint
  sensitive   = true
}

output "aurora_secondary_reader_endpoint" {
  description = "DR Aurora reader endpoint"
  value       = module.aurora.secondary_cluster_reader_endpoint
  sensitive   = true
}

output "s3_bucket_arn" {
  description = "DR S3 bucket ARN (CRR destination)"
  value       = module.s3.bucket_arn
}

output "asg_name" {
  description = "DR ASG name"
  value       = module.asg.asg_name
}

output "backup_vault_arn" {
  description = "DR backup vault ARN (used by primary for cross-region copy)"
  value       = module.backup.backup_vault_arn
}

output "backup_vault_name" {
  description = "DR backup vault name"
  value       = module.backup.backup_vault_name
}

output "dashboard_url" {
  description = "DR CloudWatch dashboard URL"
  value       = module.cloudwatch.dashboard_url
}
