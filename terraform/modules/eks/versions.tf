# Provider constraints for the eks module (PETPLAT-12).
# Spec: docs/technical-spec.md#eks-cluster
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    # Used only to read the TLS thumbprint of the cluster OIDC issuer.
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }
}
