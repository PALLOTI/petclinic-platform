# Outputs for the ecr module (PETPLAT-18). Keys are service names.
# Spec: docs/technical-spec.md#module-ecr

output "repository_urls" {
  description = "Map of service_name → ECR repository URL (<account>.dkr.ecr.<region>.amazonaws.com/<project>-<env>/<service>)."
  value       = { for k, r in aws_ecr_repository.this : k => r.repository_url }
}

output "repository_arns" {
  description = "Map of service_name → ECR repository ARN."
  value       = { for k, r in aws_ecr_repository.this : k => r.arn }
}

output "environment" {
  description = "Deployment environment this module instance manages (dev or prod)."
  value       = var.environment
}

output "image_tag_mutability" {
  description = "Effective tag mutability applied to every repository (MUTABLE for dev, IMMUTABLE for prod unless overridden)."
  value       = local.image_tag_mutability
}
