output "global_cluster_id" {
  description = "ID of the Aurora Global Cluster"
  value       = var.is_primary ? aws_rds_global_cluster.this[0].id : null
}

output "global_cluster_arn" {
  description = "ARN of the Aurora Global Cluster"
  value       = var.is_primary ? aws_rds_global_cluster.this[0].arn : null
}

output "primary_cluster_id" {
  description = "ID of the primary cluster"
  value       = var.is_primary ? aws_rds_cluster.primary[0].id : null
}

output "primary_cluster_endpoint" {
  description = "Writer endpoint of the primary cluster"
  value       = var.is_primary ? aws_rds_cluster.primary[0].endpoint : null
}

output "primary_cluster_reader_endpoint" {
  description = "Reader endpoint of the primary cluster"
  value       = var.is_primary ? aws_rds_cluster.primary[0].reader_endpoint : null
}

output "secondary_cluster_id" {
  description = "ID of the secondary cluster (DR)"
  value       = var.is_secondary ? aws_rds_cluster.secondary[0].id : null
}

output "secondary_cluster_endpoint" {
  description = "Endpoint of the secondary cluster (DR)"
  value       = var.is_secondary ? aws_rds_cluster.secondary[0].endpoint : null
}

output "secondary_cluster_reader_endpoint" {
  description = "Reader endpoint of the secondary cluster"
  value       = var.is_secondary ? aws_rds_cluster.secondary[0].reader_endpoint : null
}
