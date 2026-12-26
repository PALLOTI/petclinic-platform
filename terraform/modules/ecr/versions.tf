# Provider constraints for the ecr module (PETPLAT-18).
# Spec: docs/technical-spec.md#ecr-container-registry
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}
