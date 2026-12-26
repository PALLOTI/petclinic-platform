# Outputs for the github-oidc module (PETPLAT-52).
# Spec: docs/technical-spec.md#github-secrets (AWS_ROLE_ARN)

output "github_actions_role_arn" {
  description = "ARN of the role for aws-actions/configure-aws-credentials. Store as the AWS_ROLE_ARN GitHub secret in the application repo."
  value       = aws_iam_role.github_actions.arn
}

output "github_actions_role_name" {
  description = "Name of the GitHub Actions IAM role."
  value       = aws_iam_role.github_actions.name
}

output "oidc_provider_arn" {
  description = "ARN of the GitHub OIDC identity provider used by the role."
  value       = local.oidc_provider_arn
}

output "app_repo_subject" {
  description = "OIDC subject claim the role trusts (application repo, main branch)."
  value       = local.app_repo_subject
}
