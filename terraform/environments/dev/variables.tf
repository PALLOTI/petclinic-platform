# Input variables for this environment root module (PETPLAT-5).

variable "aws_region" {
  description = "AWS region for all resources."
  type        = string
  default     = "eu-central-1"
}

variable "environment" {
  description = "Deployment environment name. Must be dev or prod."
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be either \"dev\" or \"prod\"."
  }
}

variable "project" {
  description = "Project name, used in resource names and the Project tag."
  type        = string
  default     = "petclinic"
}

variable "eks_public_access_cidrs" {
  description = "CIDRs allowed to reach the public EKS API endpoint, e.g. [\"203.0.113.7/32\"]. Set in terraform.tfvars (gitignored). 0.0.0.0/0 is rejected by the module."
  type        = list(string)
}

variable "cluster_admin_principal_arns" {
  description = "IAM user/role ARNs granted EKS cluster admin, e.g. the deploying principal (PETPLAT-14). Set in terraform.tfvars (gitignored)."
  type        = list(string)
}

variable "dns_hosted_zone_id" {
  description = "ID of the existing public Route 53 hosted zone (manually created, delegated from Namecheap). Looked up by the dns module, never created. Set in terraform.tfvars (gitignored)."
  type        = string
}

variable "domain_name" {
  description = "FQDN for this environment's app, e.g. petclinic-dev.<domain> (spec: dev petclinic-dev.{domain}, prod petclinic.{domain}). Set in terraform.tfvars (gitignored)."
  type        = string
}

variable "dns_create_alb_record" {
  description = "Create the Route 53 alias record to the ALB. Keep false for the first apply; set true after the ingress has created the ALB."
  type        = bool
  default     = false
}


variable "alb_name" {
  type    = string
  default = ""
}

variable "github_owner" {
  description = "GitHub owner of the application repo fork (spring-petclinic-microservices). Derived from its origin remote; used in the OIDC trust subject."
  type        = string
  default     = "PALLOTI"
}

variable "openai_api_key" {
  description = "OpenAI API key for genai-service, stored in petclinic/dev/openai-api-key (PETPLAT-33). Sensitive. Set in terraform.tfvars (gitignored) or TF_VAR_openai_api_key. Never hardcode."
  type        = string
  sensitive   = true
}

variable "create_config_server_git_secrets" {
  description = "Create petclinic/dev/config-server/git-{username,password} secrets (optional, PETPLAT-33)."
  type        = bool
  default     = false
}

variable "config_server_git_username" {
  description = "Optional Config Server Git username. Used only when create_config_server_git_secrets = true. Sensitive."
  type        = string
  default     = null
  sensitive   = true
}

variable "config_server_git_password" {
  description = "Optional Config Server Git password or token. Used only when create_config_server_git_secrets = true. Sensitive."
  type        = string
  default     = null
  sensitive   = true
}