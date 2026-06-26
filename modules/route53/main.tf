#######################################################################################################################
# Route 53 Module - DNS Failover Configuration
# Creates health checks, primary and secondary records with failover routing policy.
# This is THE layer that makes DR actually happen - without it, traffic never reaches DR.
#######################################################################################################################

# Health check for primary ALB
resource "aws_route53_health_check" "primary" {
  fqdn              = var.primary_alb_dns
  port              = 80
  type              = "HTTP"
  resource_path     = "/health"
  failure_threshold = 3
  request_interval  = 10

  measure_latency = true

  tags = merge(var.tags, { Name = "${var.environment}-primary-hc" })
}

# Health check for secondary (DR) ALB
resource "aws_route53_health_check" "secondary" {
  fqdn              = var.secondary_alb_dns
  port              = 80
  type              = "HTTP"
  resource_path     = "/health"
  failure_threshold = 3
  request_interval  = 10

  measure_latency = true

  tags = merge(var.tags, { Name = "${var.environment}-secondary-hc" })
}

# Primary record (failover policy: PRIMARY)
resource "aws_route53_record" "primary" {
  zone_id = var.hosted_zone_id
  name    = var.record_name
  type    = "A"

  alias {
    name                   = var.primary_alb_dns
    zone_id                = var.primary_alb_zone_id
    evaluate_target_health = true
  }

  failover_routing_policy {
    type = "PRIMARY"
  }

  health_check_id = aws_route53_health_check.primary.id

  set_identifier = "primary"
}

# Secondary record (failover policy: SECONDARY)
resource "aws_route53_record" "secondary" {
  zone_id = var.hosted_zone_id
  name    = var.record_name
  type    = "A"

  alias {
    name                   = var.secondary_alb_dns
    zone_id                = var.secondary_alb_zone_id
    evaluate_target_health = true
  }

  failover_routing_policy {
    type = "SECONDARY"
  }

  health_check_id = aws_route53_health_check.secondary.id

  set_identifier = "secondary"
}

# CloudWatch alarms for failover events (alerts when traffic shifts to DR)
resource "aws_cloudwatch_metric_alarm" "primary_health" {
  alarm_name          = "${var.environment}-primary-endpoint-unhealthy"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 1
  metric_name         = "HealthCheckStatus"
  namespace           = "AWS/Route53"
  period              = 60
  statistic           = "Minimum"
  threshold           = 1
  alarm_description   = "Primary endpoint health check failed - traffic should be failing over to DR"

  dimensions = {
    HealthCheckId = aws_route53_health_check.primary.id
  }

  alarm_actions = var.alarm_notification_arn != "" ? [var.alarm_notification_arn] : []

  tags = var.tags
}

resource "aws_cloudwatch_metric_alarm" "secondary_health" {
  alarm_name          = "${var.environment}-secondary-endpoint-unhealthy"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 1
  metric_name         = "HealthCheckStatus"
  namespace           = "AWS/Route53"
  period              = 60
  statistic           = "Minimum"
  threshold           = 1
  alarm_description   = "DR (secondary) endpoint health check failed - DR region may not be ready for failover"

  dimensions = {
    HealthCheckId = aws_route53_health_check.secondary.id
  }

  alarm_actions = var.alarm_notification_arn != "" ? [var.alarm_notification_arn] : []

  tags = var.tags
}
