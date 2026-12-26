# Input variables for the secrets module (PETPLAT-33).
# Spec: docs/technical-spec.md#secrets-management and #module-secrets
#
# Scope: NON-RDS application secrets only. RDS credentials are owned by the rds
# module (PETPLAT-23) and must not be created here.
#
# Secret VALUES are never hardcoded. They are supplied as sensitive variables,
# typically from terraform.tfvars (gitignored) or TF_VAR_* environment variables.

variable "project" {
  description = "Project name, used in secret names and tags."
  type        = string
  default     = "petclinic"
}

variable "environment" {
  description = "Deployment environment. Must be dev or prod."
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be either \"dev\" or \"prod\"."
  }
}

variable "openai_api_key" {
  description = "OpenAI API key value for genai-service. Stored in petclinic/{env}/openai-api-key. Supply via terraform.tfvars or TF_VAR_openai_api_key; never commit it."
  type        = string
  sensitive   = true

  validation {
    condition     = length(trimspace(var.openai_api_key)) > 0 && var.openai_api_key != "REPLACE_ME"
    error_message = "openai_api_key must be set to the real key. It must not be empty or the \"REPLACE_ME\" example placeholder."
  }
}

variable "create_config_server_git_secrets" {
  description = "Create the optional config-server Git credential secrets. Boolean flag (not derived from the sensitive values) so Terraform can use it in count."
  type        = bool
  default     = false
}

variable "config_server_git_username" {
  description = "Optional Git username for the Config Server's Git-backed configuration. Used only when create_config_server_git_secrets = true."
  type        = string
  default     = null
  sensitive   = true

  validation {
    condition     = var.config_server_git_username == null ? true : length(trimspace(var.config_server_git_username)) > 0
    error_message = "config_server_git_username must not be empty when set."
  }
}

variable "config_server_git_password" {
  description = "Optional Git password or token for the Config Server's Git-backed configuration. Used only when create_config_server_git_secrets = true."
  type        = string
  default     = null
  sensitive   = true

  validation {
    condition     = var.config_server_git_password == null ? true : length(trimspace(var.config_server_git_password)) > 0
    error_message = "config_server_git_password must not be empty when set."
  }
}

variable "secret_recovery_window_in_days" {
  description = "Recovery window for secrets on deletion. 0 forces immediate deletion, 7-30 allows restore."
  type        = number
  default     = 7

  validation {
    condition     = var.secret_recovery_window_in_days == 0 || (var.secret_recovery_window_in_days >= 7 && var.secret_recovery_window_in_days <= 30)
    error_message = "secret_recovery_window_in_days must be 0 or between 7 and 30."
  }
}

variable "tags" {
  description = "Additional tags. Mandatory tags (Project, Environment, ManagedBy) always win."
  type        = map(string)
  default     = {}
}
