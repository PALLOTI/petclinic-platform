# Secrets module: non-RDS application secrets in AWS Secrets Manager (PETPLAT-33).
# Spec: docs/technical-spec.md#secrets-management and #module-secrets
#
# Secrets are encrypted with the default aws/secretsmanager KMS key (spec).
# They are synced into the cluster by External Secrets Operator (PETPLAT-34/36).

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
# OpenAI API key for genai-service (PETPLAT-33). Plaintext secret per spec.
# ---------------------------------------------------------------------------

resource "aws_secretsmanager_secret" "openai_api_key" {
  name                    = "${var.project}/${var.environment}/openai-api-key"
  description             = "OpenAI API key for genai-service in ${local.name_prefix}. Synced to Kubernetes by External Secrets Operator."
  recovery_window_in_days = var.secret_recovery_window_in_days

  tags = merge(local.tags, { Name = "${var.project}/${var.environment}/openai-api-key" })
}

resource "aws_secretsmanager_secret_version" "openai_api_key" {
  secret_id     = aws_secretsmanager_secret.openai_api_key.id
  secret_string = var.openai_api_key
}

# ---------------------------------------------------------------------------
# Optional Config Server Git credentials (PETPLAT-33). Created only when the
# boolean flag is set. Each is a separate plaintext secret.
# ---------------------------------------------------------------------------

resource "aws_secretsmanager_secret" "config_server_git_username" {
  count = var.create_config_server_git_secrets ? 1 : 0

  name                    = "${var.project}/${var.environment}/config-server/git-username"
  description             = "Git username for the Config Server in ${local.name_prefix}."
  recovery_window_in_days = var.secret_recovery_window_in_days

  tags = merge(local.tags, { Name = "${var.project}/${var.environment}/config-server/git-username" })
}

resource "aws_secretsmanager_secret_version" "config_server_git_username" {
  count = var.create_config_server_git_secrets ? 1 : 0

  secret_id     = aws_secretsmanager_secret.config_server_git_username[0].id
  secret_string = var.config_server_git_username

  lifecycle {
    precondition {
      condition     = var.config_server_git_username != null
      error_message = "config_server_git_username must be set when create_config_server_git_secrets = true."
    }
  }
}

resource "aws_secretsmanager_secret" "config_server_git_password" {
  count = var.create_config_server_git_secrets ? 1 : 0

  name                    = "${var.project}/${var.environment}/config-server/git-password"
  description             = "Git password or token for the Config Server in ${local.name_prefix}."
  recovery_window_in_days = var.secret_recovery_window_in_days

  tags = merge(local.tags, { Name = "${var.project}/${var.environment}/config-server/git-password" })
}

resource "aws_secretsmanager_secret_version" "config_server_git_password" {
  count = var.create_config_server_git_secrets ? 1 : 0

  secret_id     = aws_secretsmanager_secret.config_server_git_password[0].id
  secret_string = var.config_server_git_password

  lifecycle {
    precondition {
      condition     = var.config_server_git_password != null
      error_message = "config_server_git_password must be set when create_config_server_git_secrets = true."
    }
  }
}
