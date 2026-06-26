#######################################################################################################################
# VPC Module Outputs
#######################################################################################################################

output "vpc_id" {
  description = "ID of the VPC"
  value       = aws_vpc.this.id
}

output "vpc_cidr_block" {
  description = "CIDR block of the VPC"
  value       = aws_vpc.this.cidr_block
}

output "public_subnet_ids" {
  description = "List of public subnet IDs"
  value       = [for s in aws_subnet.public : s.id]
}

output "private_app_subnet_ids" {
  description = "List of private app subnet IDs"
  value       = [for s in aws_subnet.private_app : s.id]
}

output "private_data_subnet_ids" {
  description = "List of private data subnet IDs"
  value       = [for s in aws_subnet.private_data : s.id]
}

output "availability_zones" {
  description = "List of availability zones used"
  value       = var.availability_zones
}

output "nat_gateway_ips" {
  description = "List of NAT Gateway Elastic IPs"
  value       = [for e in aws_eip.nat : e.public_ip]
}

output "vpc_flow_log_group" {
  description = "CloudWatch Log Group name for VPC flow logs"
  value       = aws_cloudwatch_log_group.flow_log.name
}
