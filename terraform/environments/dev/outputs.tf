# Outputs for the dev environment (added as modules are wired in).

output "vpc_id" {
  description = "dev VPC ID."
  value       = module.vpc.vpc_id
}

output "public_subnet_ids" {
  description = "dev public subnet IDs."
  value       = module.vpc.public_subnet_ids
}

output "eks_cluster_sg_id" {
  description = "dev EKS cluster security group ID."
  value       = module.vpc.eks_cluster_sg_id
}

output "eks_node_sg_id" {
  description = "dev EKS node security group ID."
  value       = module.vpc.eks_node_sg_id
}

output "rds_sg_id" {
  description = "dev RDS security group ID."
  value       = module.vpc.rds_sg_id
}

output "alb_sg_id" {
  description = "dev ALB security group ID."
  value       = module.vpc.alb_sg_id
}

output "eks_cluster_name" {
  description = "dev EKS cluster name."
  value       = module.eks.cluster_name
}

output "eks_cluster_endpoint" {
  description = "dev EKS API server endpoint."
  value       = module.eks.cluster_endpoint
}

output "eks_oidc_provider_arn" {
  description = "dev EKS OIDC provider ARN (IRSA)."
  value       = module.eks.oidc_provider_arn
}

output "eks_node_group_name" {
  description = "dev EKS managed node group name."
  value       = module.eks.node_group_name
}

output "eks_ebs_csi_role_arn" {
  description = "dev IRSA role ARN for the EBS CSI driver."
  value       = module.eks.ebs_csi_role_arn
}

output "eks_kubeconfig_command" {
  description = "Run to configure kubectl for the dev cluster."
  value       = module.eks.kubeconfig_command
}

output "ecr_repository_urls" {
  description = "dev ECR repository URLs keyed by service name (petclinic-dev/<service>)."
  value       = module.ecr.repository_urls
}

output "ecr_repository_arns" {
  description = "dev ECR repository ARNs keyed by service name."
  value       = module.ecr.repository_arns
}

output "rds_endpoint" {
  description = "dev RDS MySQL endpoint hostname."
  value       = module.rds.endpoint
}

output "rds_port" {
  description = "dev RDS MySQL port."
  value       = module.rds.port
}

output "rds_db_instance_id" {
  description = "dev RDS DB instance identifier."
  value       = module.rds.db_instance_id
}

output "rds_secret_arn" {
  description = "dev Secrets Manager ARN for petclinic/dev/rds-credentials."
  value       = module.rds.secret_arn
}

output "dns_zone_id" {
  description = "Route 53 hosted zone ID (looked up)."
  value       = module.dns.zone_id
}

output "dns_zone_name_servers" {
  description = "Route 53 nameservers. Must match the Namecheap delegation."
  value       = module.dns.zone_name_servers
}

output "dns_certificate_arn" {
  description = "Validated ACM wildcard certificate ARN for the ingress annotation."
  value       = module.dns.certificate_arn
}

output "dns_app_hostname" {
  description = "App FQDN for this environment."
  value       = module.dns.app_hostname
}

output "eks_lb_controller_role_arn" {
  description = "IRSA role ARN for the AWS Load Balancer Controller. Pass to scripts/install-lb-controller.sh."
  value       = module.eks.lb_controller_role_arn
}

output "eso_role_arn" {
  description = "dev IRSA role ARN for External Secrets Operator (PETPLAT-37). Used by scripts/install-external-secrets.sh."
  value       = module.eks.eso_role_arn
}

output "github_actions_role_arn" {
  description = "dev IAM role ARN for the app repo build workflow (OIDC). Store as the AWS_ROLE_ARN secret in spring-petclinic-microservices."
  value       = module.github_oidc.github_actions_role_arn
}

output "github_oidc_provider_arn" {
  description = "ARN of the GitHub Actions OIDC provider used by the CI role."
  value       = module.github_oidc.oidc_provider_arn
}

output "openai_secret_arn" {
  description = "dev Secrets Manager ARN for petclinic/dev/openai-api-key."
  value       = module.secrets.openai_secret_arn
}

output "config_server_git_username_secret_arn" {
  description = "dev Secrets Manager ARN for the Config Server Git username, or null when not created."
  value       = module.secrets.config_server_git_username_secret_arn
}

output "config_server_git_password_secret_arn" {
  description = "dev Secrets Manager ARN for the Config Server Git password, or null when not created."
  value       = module.secrets.config_server_git_password_secret_arn
}
