# Outputs for the secrets module (PETPLAT-33).
# Spec: docs/technical-spec.md#module-secrets

output "openai_secret_arn" {
  description = "Secrets Manager ARN for petclinic/{env}/openai-api-key. Consumed by the OpenAI ExternalSecret (PETPLAT-36)."
  value       = aws_secretsmanager_secret.openai_api_key.arn
}

output "config_server_git_username_secret_arn" {
  description = "Secrets Manager ARN for petclinic/{env}/config-server/git-username, or null when create_config_server_git_secrets is false."
  value       = one(aws_secretsmanager_secret.config_server_git_username[*].arn)
}

output "config_server_git_password_secret_arn" {
  description = "Secrets Manager ARN for petclinic/{env}/config-server/git-password, or null when create_config_server_git_secrets is false."
  value       = one(aws_secretsmanager_secret.config_server_git_password[*].arn)
}
