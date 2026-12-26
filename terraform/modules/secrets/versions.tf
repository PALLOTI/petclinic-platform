# Provider constraints for the secrets module (PETPLAT-33).
# Spec: docs/technical-spec.md#module-secrets
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}
