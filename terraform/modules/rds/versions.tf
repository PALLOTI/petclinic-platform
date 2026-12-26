# Provider constraints for the rds module (PETPLAT-22, PETPLAT-23).
# Spec: docs/technical-spec.md#rds-database
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}
