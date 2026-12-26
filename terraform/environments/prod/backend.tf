# Remote state backend for the prod environment (PETPLAT-3 / PETPLAT-4).
# Spec: docs/technical-spec.md#terraform-state-backend
#
# The bucket name contains the AWS account ID (petclinic-terraform-state-389010898016),
# so it is supplied at init time instead of being hardcoded here:
#
#   terraform init -backend-config="bucket=petclinic-terraform-state-389010898016"
#
# The bucket is created once by scripts/bootstrap-state.sh.
terraform {
  backend "s3" {
    key            = "petclinic/prod/terraform.tfstate"
    region         = "eu-central-1"
    encrypt        = true                        # SSE at rest for the state file
    dynamodb_table = "petclinic-terraform-locks" # state locking
  }
}
