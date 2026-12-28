# GitHub Actions OIDC federation (PETPLAT-52).
# Lets the build workflow in the application repo assume an IAM role via
# sts:AssumeRoleWithWebIdentity. No long-lived AWS keys are created.
# Spec: docs/technical-spec.md#oidc-federation-no-long-lived-credentials

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id

  github_oidc_url = "https://token.actions.githubusercontent.com"

  # GitHub's OIDC subject claim for a branch push is
  # repo:<owner>/<repo>:ref:refs/heads/<branch>
  app_repo_subject = "repo:${var.github_owner}@172224805/${var.app_repo_name}@1472793553:ref:refs/heads/${var.app_repo_branch}"

  # Whichever provider applies: the one created here, or the existing one looked up by URL.
  oidc_provider_arn = var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn

  role_name = coalesce(var.role_name, "petclinic-${var.environment}-github-actions-role")

  # ECR repositories: <project>-<env>/<service>, the same naming used by modules/ecr.
  ecr_repository_arns = [
    for service in var.service_names :
    "arn:aws:ecr:${var.aws_region}:${local.account_id}:repository/${var.project}-${var.environment}/${service}"
  ]

  common_tags = merge(var.tags, {
    Project     = "petclinic"
    Environment = var.environment
    ManagedBy   = "terraform"
  })
}

resource "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 1 : 0

  url            = local.github_oidc_url
  client_id_list = ["sts.amazonaws.com"]

  # GitHub's published root CA thumbprints. Kept for compatibility; AWS validates
  # GitHub's certificate chain against its trusted CA library regardless.
  thumbprint_list = [
    "6938fd4d98bab03faadb97b34396831e3780aea1",
    "1c58a3a8518e8759bf075b76b750d4f2df264fcd",
  ]

  tags = local.common_tags
}

# Used when create_oidc_provider = false: the provider already exists in this account.
data "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 0 : 1

  url = local.github_oidc_url
}

data "aws_iam_policy_document" "github_trust" {
  statement {
    sid     = "AllowAppRepoMainBranchOnly"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Exact match only. Restricts the role to the application repo (fork)
    # on the main branch. The platform repo and other branches/repos are excluded.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [local.app_repo_subject]
    }
  }
}

data "aws_iam_policy_document" "ecr_push" {
  # ecr:GetAuthorizationToken does not support resource-level permissions in AWS;
  # it must be granted on "*". It returns a token only and grants no push rights by itself.
  statement {
    sid       = "EcrGetAuthorizationToken"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  # Push-only actions, scoped to the eight petclinic-{env}/* repositories.
  statement {
    sid    = "EcrPushImages"
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:BatchGetImage",
      "ecr:PutImage",
    ]
    resources = local.ecr_repository_arns
  }
}

resource "aws_iam_role" "github_actions" {
  name               = local.role_name
  description        = "Assumed by the ${var.app_repo_name} GitHub Actions build workflow (${var.app_repo_branch} branch) via OIDC. ECR push only."
  assume_role_policy = data.aws_iam_policy_document.github_trust.json

  max_session_duration = 3600

  tags = local.common_tags
}

resource "aws_iam_role_policy" "ecr_push" {
  name   = "${local.role_name}-ecr-push"
  role   = aws_iam_role.github_actions.id
  policy = data.aws_iam_policy_document.ecr_push.json
}
