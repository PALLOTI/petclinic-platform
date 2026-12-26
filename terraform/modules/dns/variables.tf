# Input variables for the dns module (PETPLAT-28, PETPLAT-31).
# Spec: docs/technical-spec.md#dns-and-ingress and #module-dns

variable "project" {
  description = "Project name, used in resource names and the Project tag."
  type        = string
  default     = "petclinic"
}

variable "environment" {
  description = "Deployment environment name. Must be dev or prod."
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be either \"dev\" or \"prod\"."
  }
}

variable "hosted_zone_id" {
  description = "ID of the EXISTING public Route 53 hosted zone (created manually, delegated from Namecheap). This module looks it up and never creates or destroys it."
  type        = string

  validation {
    condition     = can(regex("^Z[A-Z0-9]+$", var.hosted_zone_id))
    error_message = "hosted_zone_id must be a Route 53 zone ID (starts with Z)."
  }
}

variable "app_hostname" {
  description = "Fully qualified hostname for this environment's app, e.g. petclinic-dev.petclinicpalloti.click. Must be inside the hosted zone's domain."
  type        = string
}

variable "create_alb_record" {
  description = "Create the alias A record app_hostname -> ALB. Keep false until the ingress has created the ALB (first apply); set true afterwards (PETPLAT-31)."
  type        = bool
  default     = false
}

variable "alb_name" {
  description = "Name of the ALB created by the AWS Load Balancer Controller. Must equal the alb.ingress.kubernetes.io/load-balancer-name annotation in k8s/base/ingress/ingress.yaml. Only read when create_alb_record = true."
  type        = string
  default     = ""

  validation {
    condition     = length(var.alb_name) <= 32
    error_message = "ALB names are limited to 32 characters."
  }
}

variable "tags" {
  description = "Additional tags merged onto taggable resources in the module (ACM certificate)."
  type        = map(string)
  default     = {}
}
