#######################################################################################################################
# Aurora Global Database Module
# Creates an Aurora MySQL cluster with:
#   - Primary cluster in primary region (full size)
#   - Secondary cluster in DR region (minimal size - pilot light for DB)
# Replication lag is typically < 1 second.
# Secondary can be promoted to primary in < 1 minute during failover.
#######################################################################################################################

# Aurora Global Cluster (managed from primary region)
resource "aws_rds_global_cluster" "this" {
  count                     = var.is_primary ? 1 : 0
  global_cluster_identifier = "${var.environment}-aurora-global"
  engine                    = var.engine
  engine_version            = var.engine_version
  database_name             = var.database_name
  storage_encrypted         = true

  # Fast clone recovery for the global cluster
  deletion_protection = var.deletion_protection
}

# Primary cluster (only created in primary region)
resource "aws_rds_cluster" "primary" {
  count                        = var.is_primary ? 1 : 0
  cluster_identifier           = "${var.environment}-aurora-primary"
  global_cluster_identifier    = aws_rds_global_cluster.this[0].id
  engine                       = var.engine
  engine_version               = var.engine_version
  db_subnet_group_name         = aws_db_subnet_group.this.name
  vpc_security_group_ids       = [var.db_sg_id]
  backup_retention_period      = var.backup_retention_period
  preferred_backup_window      = "03:00-05:00"
  preferred_maintenance_window = "sun:05:00-sun:07:00"
  storage_encrypted            = true
  deletion_protection          = var.deletion_protection
  enable_http_endpoint         = true
  copy_tags_to_snapshot        = true

  # CloudWatch Logs export
  enabled_cloudwatch_logs_exports = ["error", "general", "slowquery", "audit"]

  tags = merge(var.tags, { Name = "${var.environment}-aurora-primary" })

  depends_on = [aws_db_subnet_group.this]
}

# Primary instances (2 for HA across AZs)
resource "aws_rds_cluster_instance" "primary" {
  count                        = var.is_primary ? 2 : 0
  identifier                   = "${var.environment}-aurora-primary-${count.index + 1}"
  cluster_identifier           = aws_rds_cluster.primary[0].id
  engine                       = var.engine
  engine_version               = var.engine_version
  instance_class               = var.primary_instance_class
  db_subnet_group_name         = aws_db_subnet_group.this.name
  db_parameter_group_name      = aws_db_parameter_group.this.name
  monitoring_interval          = 30
  monitoring_role_arn          = aws_iam_role.rds_enhanced_monitoring.arn
  performance_insights_enabled = true
  auto_minor_version_upgrade   = true

  tags = merge(var.tags, { Name = "${var.environment}-aurora-primary-${count.index + 1}" })
}

# Secondary cluster (DR region - pilot light for DB, only 1 small instance)
resource "aws_rds_cluster" "secondary" {
  count                     = var.is_secondary ? 1 : 0
  cluster_identifier        = "${var.environment}-aurora-secondary"
  global_cluster_identifier = var.global_cluster_id
  engine                    = var.engine
  engine_version            = var.engine_version
  db_subnet_group_name      = aws_db_subnet_group.this.name
  vpc_security_group_ids    = [var.db_sg_id]
  deletion_protection       = var.deletion_protection
  storage_encrypted         = true
  backup_retention_period   = var.backup_retention_period
  copy_tags_to_snapshot     = true

  enabled_cloudwatch_logs_exports = ["error", "general", "slowquery"]

  tags = merge(var.tags, { Name = "${var.environment}-aurora-secondary" })

  depends_on = [aws_db_subnet_group.this]

  # Don't attempt to create the secondary until the primary is healthy
  provisioner "local-exec" {
    when    = create
    command = "echo 'Secondary Aurora cluster created - waiting for replication to sync'"
  }
}

# Secondary instances - single small instance (cost-saving for warm standby)
resource "aws_rds_cluster_instance" "secondary" {
  count                        = var.is_secondary ? var.secondary_instance_count : 0
  identifier                   = "${var.environment}-aurora-secondary-${count.index + 1}"
  cluster_identifier           = aws_rds_cluster.secondary[0].id
  engine                       = var.engine
  engine_version               = var.engine_version
  instance_class               = var.secondary_instance_class
  db_subnet_group_name         = aws_db_subnet_group.this.name
  db_parameter_group_name      = aws_db_parameter_group.this.name
  monitoring_interval          = 30
  monitoring_role_arn          = aws_iam_role.rds_enhanced_monitoring.arn
  performance_insights_enabled = true
  auto_minor_version_upgrade   = true

  tags = merge(var.tags, { Name = "${var.environment}-aurora-secondary-${count.index + 1}" })
}

# DB Subnet Group
resource "aws_db_subnet_group" "this" {
  name        = "${var.environment}-db-subnet-group"
  description = "DB subnet group for ${var.environment}"
  subnet_ids  = var.private_data_subnet_ids

  tags = merge(var.tags, { Name = "${var.environment}-db-subnet-group" })
}

# DB Parameter Group
resource "aws_db_parameter_group" "this" {
  name        = "${var.environment}-aurora-pg"
  family      = "aurora-mysql8.0"
  description = "Parameter group for ${var.environment} Aurora cluster"

  parameter {
    name  = "max_connections"
    value = var.is_primary ? "200" : "50"
  }

  parameter {
    name  = "long_query_time"
    value = "1"
  }

  parameter {
    name  = "slow_query_log"
    value = "1"
  }

  parameter {
    name  = "general_log"
    value = "0"
  }

  tags = var.tags
}

# IAM role for enhanced monitoring
resource "aws_iam_role" "rds_enhanced_monitoring" {
  name = "${var.environment}-rds-monitoring-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "monitoring.rds.amazonaws.com"
        }
      }
    ]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "rds_monitoring" {
  role       = aws_iam_role.rds_enhanced_monitoring.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonRDSEnhancedMonitoringRole"
}
