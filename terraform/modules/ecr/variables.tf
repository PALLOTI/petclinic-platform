# Input variables for the ecr module (PETPLAT-18, PETPLAT-19).
# Spec: docs/technical-spec.md#ecr-container-registry

variable "project" {
  description = "Project name. Used in the repository namespace (<project>-<env>/<service>) and tags."
  type        = string
  default     = "petclinic"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]*$", var.project))
    error_message = "project must be lowercase letters, digits, and hyphens (ECR naming)."
  }
}

variable "environment" {
  description = "Deployment environment name. Must be dev or prod. Used in the repository namespace and to pick the default tag mutability."
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be either \"dev\" or \"prod\"."
  }
}

variable "service_names" {
  description = "Microservice names. One ECR repository is created per name: <project>-<env>/<service>."
  type        = list(string)

  validation {
    condition     = length(var.service_names) > 0 && length(distinct(var.service_names)) == length(var.service_names)
    error_message = "service_names must be non-empty and contain no duplicates."
  }

  validation {
    condition     = alltrue([for s in var.service_names : can(regex("^[a-z0-9][a-z0-9-]*$", s))])
    error_message = "Each service name must be lowercase letters, digits, and hyphens, starting with a letter or digit (ECR naming)."
  }
}

variable "image_tag_mutability" {
  description = "ECR tag mutability override. Null (default) derives it from the environment: MUTABLE for dev, IMMUTABLE for prod."
  type        = string
  default     = null

  validation {
    condition     = var.image_tag_mutability == null || contains(["MUTABLE", "IMMUTABLE"], var.image_tag_mutability)
    error_message = "image_tag_mutability must be null, MUTABLE, or IMMUTABLE."
  }
}

variable "tags" {
  description = "Additional tags merged onto every repository. The mandatory Project, Environment, and ManagedBy tags always win."
  type        = map(string)
  default     = {}
}
