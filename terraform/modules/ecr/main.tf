# ECR module (PETPLAT-18 repositories, PETPLAT-19 lifecycle + tag immutability).
# Spec: docs/technical-spec.md#ecr-container-registry and #terraform-modules
#
# One private repository per service under the petclinic-{env}/ namespace, e.g.
# petclinic-dev/config-server. Scan-on-push and AES256 encryption on every repo.

locals {
  common_tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
  }

  # Caller tags first so the mandatory tags above always win.
  tags = merge(var.tags, local.common_tags)

  # Spec: MUTABLE for dev (re-push same tag while developing), IMMUTABLE for prod.
  image_tag_mutability = coalesce(var.image_tag_mutability, var.environment == "prod" ? "IMMUTABLE" : "MUTABLE")

  # Spec (ECR Container Registry) and PETPLAT-19 policy:
  #  - rule 1: keep the last 10 tagged images, expire the rest
  #  - rule 2: expire untagged images 7 days after push
  lifecycle_policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Keep last 10 tagged images"
        selection = {
          tagStatus      = "tagged"
          tagPatternList = ["*"]
          countType      = "imageCountMoreThan"
          countNumber    = 10
        }
        action = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Expire untagged images after 7 days"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 7
        }
        action = { type = "expire" }
      },
    ]
  })
}

resource "aws_ecr_repository" "this" {
  for_each = toset(var.service_names)

  name                 = "${var.project}-${var.environment}/${each.key}"
  image_tag_mutability = local.image_tag_mutability

  # Explicit: a repository with images cannot be deleted by a plain destroy.
  force_delete = false

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = merge(local.tags, { Name = "${var.project}-${var.environment}/${each.key}" })
}

resource "aws_ecr_lifecycle_policy" "this" {
  for_each = aws_ecr_repository.this

  repository = each.value.name
  policy     = local.lifecycle_policy
}
