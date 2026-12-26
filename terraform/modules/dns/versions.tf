# Provider constraints for the dns module (PETPLAT-28, PETPLAT-31).
# Spec: docs/technical-spec.md#dns-and-ingress
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}
