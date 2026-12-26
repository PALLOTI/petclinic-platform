# AWS provider configuration (PETPLAT-5).
# default_tags applies Project / Environment / ManagedBy to every taggable resource.
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.common_tags
  }
}

locals {
  common_tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}
