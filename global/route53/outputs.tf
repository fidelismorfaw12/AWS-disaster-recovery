output "primary_health_check_id" {
  description = "Route 53 health check ID for primary"
  value       = module.route53_failover.primary_health_check_id
}

output "secondary_health_check_id" {
  description = "Route 53 health check ID for DR"
  value       = module.route53_failover.secondary_health_check_id
}

output "record_fqdn" {
  description = "FQDN of the failover DNS record"
  value       = module.route53_failover.record_fqdn
}
