output "primary_health_check_id" {
  description = "ID of the primary health check"
  value       = aws_route53_health_check.primary.id
}

output "secondary_health_check_id" {
  description = "ID of the secondary health check"
  value       = aws_route53_health_check.secondary.id
}

output "record_fqdn" {
  description = "FQDN of the failover record"
  value       = aws_route53_record.primary.fqdn
}
