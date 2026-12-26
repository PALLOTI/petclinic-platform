# dev root module. Wired modules: vpc, eks, ecr, rds, dns, secrets, github-oidc.

# VPC, public subnets, IGW, route table, and baseline security groups (PETPLAT-9).
# Spec: docs/technical-spec.md#vpc-network-design
module "vpc" {
  source = "../../modules/vpc"

  project             = var.project
  environment         = var.environment
  vpc_cidr            = "10.0.0.0/16"
  public_subnet_cidrs = ["10.0.1.0/24", "10.0.2.0/24"]
  availability_zones  = ["eu-central-1a", "eu-central-1b"]
}

# EKS cluster petclinic-dev, managed node group, OIDC, access entries, add-ons
# (PETPLAT-15). Spec: docs/technical-spec.md#eks-cluster
module "eks" {
  source = "../../modules/eks"

  project       = var.project
  environment   = var.environment
  subnet_ids    = module.vpc.public_subnet_ids
  cluster_sg_id = module.vpc.eks_cluster_sg_id
  node_sg_id    = module.vpc.eks_node_sg_id

  public_access_cidrs  = var.eks_public_access_cidrs
  admin_principal_arns = var.cluster_admin_principal_arns

  # Dev sizing: t4g.medium (4 GiB), nodes kept failing on t4g.small. min=3 max=4 desired=3.
  node_instance_types = ["t4g.small"]
  node_min_size       = 4
  node_max_size       = 6
  node_desired_size   = 5
}
# ECR repositories petclinic-dev/<service> for all 8 services (PETPLAT-20).
# MUTABLE tags for dev (derived from environment). Spec: docs/technical-spec.md#ecr-container-registry
module "ecr" {
  source = "../../modules/ecr"

  project     = var.project
  environment = var.environment
  service_names = [
    "config-server",
    "discovery-server",
    "api-gateway",
    "customers-service",
    "visits-service",
    "vets-service",
    "genai-service",
    "admin-server",
  ]
}

# RDS MySQL petclinic-dev-mysql: shared `petclinic` database plus the
# petclinic/dev/rds-credentials secret (PETPLAT-25).
# Spec: docs/technical-spec.md#rds-database
module "rds" {
  source = "../../modules/rds"

  project           = var.project
  environment       = var.environment
  subnet_ids        = module.vpc.public_subnet_ids
  security_group_id = module.vpc.rds_sg_id

  instance_class = "db.t4g.micro" # free tier
  multi_az       = false
  # Lowered from the spec's 7 days: the AWS free plan rejects longer retention
  # (FreeTierRestrictionError on apply). 1 is the smallest non-zero value; use 0
  # (backups off) if AWS still rejects 1. Prod keeps 30 days.
  backup_retention_period = 1
  skip_final_snapshot     = true
}

# Non-RDS application secrets in Secrets Manager (PETPLAT-33): petclinic/dev/openai-api-key
# and the optional config-server Git credentials. RDS credentials stay in the rds module.
# Spec: docs/technical-spec.md#secrets-management and #module-secrets
module "secrets" {
  source = "../../modules/secrets"

  project                          = var.project
  environment                      = var.environment
  openai_api_key                   = var.openai_api_key
  create_config_server_git_secrets = var.create_config_server_git_secrets
  config_server_git_username       = var.config_server_git_username
  config_server_git_password       = var.config_server_git_password
}

# Route 53 + ACM for dev (PETPLAT-28, PETPLAT-31, PETPLAT-32). The hosted zone
# is looked up, never created. Spec: docs/technical-spec.md#dns-and-ingress
module "dns" {
  source = "../../modules/dns"

  project           = var.project
  environment       = var.environment
  hosted_zone_id    = var.dns_hosted_zone_id
  app_hostname      = var.domain_name
  create_alb_record = var.dns_create_alb_record
  alb_name          = "${var.project}-${var.environment}-alb"
}

# GitHub Actions OIDC provider + role petclinic-dev-github-actions-role (PETPLAT-52).
# Trusts only repo:<github_owner>/spring-petclinic-microservices:ref:refs/heads/main; ECR push to petclinic-dev/* only.
# create_oidc_provider = true: no GitHub OIDC provider existed in the account at check time (aws iam list-open-id-connect-providers
# showed only the EKS provider). Prod must set this to false once dev has created it.
# Spec: docs/technical-spec.md#oidc-federation-no-long-lived-credentials
module "github_oidc" {
  source = "../../modules/github-oidc"

  project              = var.project
  environment          = var.environment
  aws_region           = var.aws_region
  github_owner         = var.github_owner
  create_oidc_provider = true
}
