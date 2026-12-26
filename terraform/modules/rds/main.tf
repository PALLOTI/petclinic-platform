# RDS MySQL module (PETPLAT-22 instance, PETPLAT-23 credentials).
# Spec: docs/technical-spec.md#rds-database and #secrets-management
#
# The RDS security group (3306 from the EKS node SG only) is created by the vpc
# module (PETPLAT-8) and passed in as security_group_id. It is not duplicated here.

locals {
  name_prefix = "${var.project}-${var.environment}"

  common_tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
  }

  # Caller tags first so the mandatory tags above always win.
  tags = merge(var.tags, local.common_tags)
}

# ---------------------------------------------------------------------------
# Master credentials (PETPLAT-23)
# ---------------------------------------------------------------------------

# 32 characters. RDS MySQL rejects '/', '@', '"' and spaces in master passwords,
# so the special-character set is restricted to characters RDS accepts.
resource "random_password" "master" {
  length           = 32
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

# Secret name per spec: petclinic/{env}/rds-credentials (single JSON object).
resource "aws_secretsmanager_secret" "rds_credentials" {
  name                    = "petclinic/${var.environment}/rds-credentials"
  description             = "RDS MySQL master credentials for petclinic-${var.environment}. JSON keys: username, password."
  recovery_window_in_days = var.secret_recovery_window_in_days

  tags = merge(local.tags, { Name = "petclinic/${var.environment}/rds-credentials" })
}

resource "aws_secretsmanager_secret_version" "rds_credentials" {
  secret_id = aws_secretsmanager_secret.rds_credentials.id
  secret_string = jsonencode({
    username = var.master_username
    password = random_password.master.result
  })
}

# ---------------------------------------------------------------------------
# Networking and parameters
# ---------------------------------------------------------------------------

resource "aws_db_subnet_group" "this" {
  name        = "${local.name_prefix}-mysql-subnets"
  description = "Subnets for petclinic-${var.environment} MySQL"
  subnet_ids  = var.subnet_ids

  tags = merge(local.tags, { Name = "${local.name_prefix}-mysql-subnets" })
}

resource "aws_db_parameter_group" "this" {
  name        = "${local.name_prefix}-mysql80"
  family      = "mysql8.0"
  description = "MySQL 8.0 parameters for petclinic-${var.environment} (utf8mb4)"

  parameter {
    name         = "character_set_server"
    value        = "utf8mb4"
    apply_method = "immediate"
  }

  parameter {
    name         = "collation_server"
    value        = "utf8mb4_unicode_ci"
    apply_method = "immediate"
  }

  tags = merge(local.tags, { Name = "${local.name_prefix}-mysql80" })
}

# ---------------------------------------------------------------------------
# Instance (PETPLAT-22)
# ---------------------------------------------------------------------------

resource "aws_db_instance" "this" {
  identifier = "${local.name_prefix}-mysql"

  engine         = "mysql"
  engine_version = "8.0"
  instance_class = var.instance_class

  db_name  = var.db_name
  username = var.master_username
  password = random_password.master.result

  allocated_storage     = var.allocated_storage
  max_allocated_storage = var.max_allocated_storage
  storage_type          = "gp2"
  storage_encrypted     = true # AWS default KMS key (aws/rds)

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [var.security_group_id]
  parameter_group_name   = aws_db_parameter_group.this.name

  # Subnets are public by design (ADR-0001). The DB must still not get a public IP.
  publicly_accessible = false

  multi_az                   = var.multi_az
  backup_retention_period    = var.backup_retention_period
  copy_tags_to_snapshot      = true
  auto_minor_version_upgrade = true

  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = var.skip_final_snapshot ? null : "${local.name_prefix}-mysql-final"
  deletion_protection       = var.deletion_protection

  tags = merge(local.tags, { Name = "${local.name_prefix}-mysql" })

  lifecycle {
    # Cross-variable check. Kept as a precondition, not a variable validation,
    # because validation blocks that reference other variables need Terraform 1.9+
    # and this module allows 1.6+.
    precondition {
      condition     = var.max_allocated_storage > var.allocated_storage
      error_message = "max_allocated_storage must be greater than allocated_storage to enable storage autoscaling."
    }
  }
}
