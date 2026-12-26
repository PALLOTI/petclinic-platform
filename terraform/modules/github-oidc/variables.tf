# Input variables for the github-oidc module (PETPLAT-52).
# Spec: docs/technical-spec.md#oidc-federation-no-long-lived-credentials

variable "project" {
  description = "Project name. Used in ECR repository names (<project>-<env>/<service>) and tags."
  type        = string
  default     = "petclinic"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]*$", var.project))
    error_message = "project must be lowercase letters, digits, and hyphens (ECR naming)."
  }
}

variable "environment" {
  description = "Environment whose ECR repositories the CI role may push to. Must be dev or prod. Also used for the Environment tag."
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be either \"dev\" or \"prod\"."
  }
}

variable "aws_region" {
  description = "AWS region of the ECR repositories and the OIDC role's ECR endpoint."
  type        = string
  default     = "eu-central-1"
}

variable "github_owner" {
  description = "GitHub owner (user or org) of the application repo fork. Derived from the origin remote of ../spring-petclinic-microservices (https://github.com/PALLOTI/spring-petclinic-microservices.git). Used in the OIDC trust policy subject."
  type        = string
  default     = "PALLOTI"

  validation {
    condition     = can(regex("^[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})$", var.github_owner))
    error_message = "github_owner must be a valid GitHub username or organization name."
  }
}

variable "app_repo_name" {
  description = "Name of the application repository (fork) that builds and pushes images."
  type        = string
  default     = "spring-petclinic-microservices"
}

variable "app_repo_branch" {
  description = "Branch of the application repository allowed to assume the role."
  type        = string
  default     = "main"
}

variable "service_names" {
  description = "Microservice names. The role may push only to the ECR repositories for these services."
  type        = list(string)
  default = [
    "config-server",
    "discovery-server",
    "api-gateway",
    "customers-service",
    "visits-service",
    "vets-service",
    "genai-service",
    "admin-server",
  ]

  validation {
    condition     = length(var.service_names) > 0 && length(distinct(var.service_names)) == length(var.service_names)
    error_message = "service_names must be non-empty and contain no duplicates."
  }
}

variable "create_oidc_provider" {
  description = "true: create the IAM OIDC provider for token.actions.githubusercontent.com. false: look up an existing one by URL (only one provider per URL is allowed per account). Create it in one environment only; set false in the other."
  type        = bool
  default     = true
}

variable "role_name" {
  description = "Name of the IAM role assumed by GitHub Actions. Null (default) derives petclinic-<environment>-github-actions-role so dev and prod roles cannot collide."
  type        = string
  default     = null
}

variable "tags" {
  description = "Additional tags. The mandatory Project, Environment, and ManagedBy tags always win."
  type        = map(string)
  default     = {}
}
