# prod root module. Wired modules: vpc, eks, rds, dns, secrets.

# VPC, public subnets, IGW, route table, and baseline security groups (PETPLAT-10).
# Spec: docs/technical-spec.md#vpc-network-design
module "vpc" {
  source = "../../modules/vpc"

  project             = var.project
  environment         = var.environment
  vpc_cidr            = "10.1.0.0/16"
  public_subnet_cidrs = ["10.1.1.0/24", "10.1.2.0/24"]
  availability_zones  = ["eu-central-1a", "eu-central-1b"]
}

# EKS cluster petclinic-prod, managed node group, OIDC, access entries, add-ons
# (PETPLAT-17). Spec: docs/technical-spec.md#eks-cluster
module "eks" {
  source = "../../modules/eks"

  project       = var.project
  environment   = var.environment
  subnet_ids    = module.vpc.public_subnet_ids
  cluster_sg_id = module.vpc.eks_cluster_sg_id
  node_sg_id    = module.vpc.eks_node_sg_id

  public_access_cidrs  = var.eks_public_access_cidrs
  admin_principal_arns = var.cluster_admin_principal_arns

  # Prod sizing per spec (same as dev for this learning project): t4g.small ARM,
  # min=2 max=4 desired=2.
  node_instance_types = ["t4g.small"]
  node_min_size       = 2
  node_max_size       = 4
  node_desired_size   = 2
  node_disk_size      = 20
}

# RDS MySQL petclinic-prod-mysql: shared `petclinic` database plus the
# petclinic/prod/rds-credentials secret (PETPLAT-27).
# Spec: docs/technical-spec.md#rds-database
module "rds" {
  source = "../../modules/rds"

  project           = var.project
  environment       = var.environment
  subnet_ids        = module.vpc.public_subnet_ids
  security_group_id = module.vpc.rds_sg_id

  instance_class          = "db.t4g.micro" # free tier, same as dev (learning cost optimization)
  multi_az                = false          # single-AZ; enable Multi-AZ in a real production
  backup_retention_period = 30
  skip_final_snapshot     = false
}

# Non-RDS application secrets in Secrets Manager (PETPLAT-33): petclinic/prod/openai-api-key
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

# Route 53 + ACM for prod (PETPLAT-28, PETPLAT-31, PETPLAT-32). The hosted zone
# is looked up, never created. Spec: docs/technical-spec.md#dns-and-ingress
module "dns" {
  source = "../../modules/dns"

  project           = var.project
  environment       = var.environment
  hosted_zone_id    = var.dns_hosted_zone_id
  app_hostname      = var.dns_app_hostname
  create_alb_record = var.dns_create_alb_record
  alb_name          = "${var.project}-${var.environment}-alb"
}
