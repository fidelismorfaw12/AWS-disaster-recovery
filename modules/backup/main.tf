#######################################################################################################################
# AWS Backup Module
# Centralized backup policy covering EBS, RDS, and DynamoDB (if any).
# Backups are stored in a region-local vault; cross-region copy rule ensures DR region also has backups.
#######################################################################################################################

# Primary backup vault
resource "aws_backup_vault" "this" {
  name = "${var.environment}-backup-vault"

  kms_key_arn = var.kms_key_arn

  tags = var.tags
}

# Backup plan
resource "aws_backup_plan" "this" {
  name = "${var.environment}-backup-plan"

  # Daily backup rule
  rule {
    rule_name         = "daily-backup"
    target_vault_name = aws_backup_vault.this.name
    schedule          = "cron(0 5 ? * * *)" # Daily at 5 AM UTC
    start_window      = 60
    completion_window = 1440

    lifecycle {
      delete_after       = 30
      cold_storage_after = 7
    }

    recovery_point_tags = merge(var.tags, { BackupType = "daily" })
  }

  # Weekly backup rule with cross-region copy
  rule {
    rule_name         = "weekly-backup-with-crr"
    target_vault_name = aws_backup_vault.this.name
    schedule          = "cron(0 6 ? * SUN *)" # Sunday at 6 AM UTC
    start_window      = 60
    completion_window = 1440

    lifecycle {
      delete_after       = 90
      cold_storage_after = 30
    }

    # Cross-region copy to DR region
    copy_action {
      destination_vault_arn = var.dr_backup_vault_arn

      lifecycle {
        delete_after = 90
      }
    }

    recovery_point_tags = merge(var.tags, { BackupType = "weekly" })
  }

  tags = var.tags
}

# Backup selection - what to back up
resource "aws_backup_selection" "this" {
  name         = "${var.environment}-backup-selection"
  plan_id      = aws_backup_plan.this.id
  iam_role_arn = aws_iam_role.backup.arn

  resources = var.resources_to_backup

  dynamic "selection_tag" {
    for_each = var.use_tag_based_selection ? [1] : []
    content {
      type  = "STRINGEQUALS"
      key   = "Backup"
      value = "enabled"
    }
  }
}

# IAM role for AWS Backup
resource "aws_iam_role" "backup" {
  name = "${var.environment}-backup-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "backup.amazonaws.com"
        }
      }
    ]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "backup" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "backup_restore" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}
