# Provider constraints for the github-oidc module (PETPLAT-52).
# Spec: docs/technical-spec.md#oidc-federation-no-long-lived-credentials
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}
