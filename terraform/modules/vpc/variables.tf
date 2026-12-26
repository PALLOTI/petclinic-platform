# Input variables for the vpc module (PETPLAT-6).
# Spec: docs/technical-spec.md#module-vpc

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

variable "vpc_cidr" {
  description = "CIDR block for the VPC (dev: 10.0.0.0/16, prod: 10.1.0.0/16)."
  type        = string

  validation {
    condition = (
      can(cidrhost(var.vpc_cidr, 0)) &&
      tonumber(split("/", var.vpc_cidr)[1]) >= 16 &&
      tonumber(split("/", var.vpc_cidr)[1]) <= 28
    )
    error_message = "vpc_cidr must be a valid IPv4 CIDR block with a prefix between /16 and /28 (AWS limits)."
  }
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for the public subnets. One subnet per entry, paired by index with availability_zones. EKS requires at least two."
  type        = list(string)

  validation {
    condition     = length(var.public_subnet_cidrs) >= 2 && alltrue([for c in var.public_subnet_cidrs : can(cidrhost(c, 0))])
    error_message = "public_subnet_cidrs must contain at least two valid IPv4 CIDR blocks."
  }
}

variable "availability_zones" {
  description = "Availability zones for the public subnets, paired by index with public_subnet_cidrs."
  type        = list(string)

  validation {
    condition     = length(var.availability_zones) >= 2
    error_message = "availability_zones must contain at least two zones."
  }
}

variable "tags" {
  description = "Additional tags merged onto every resource in the module."
  type        = map(string)
  default     = {}
}
