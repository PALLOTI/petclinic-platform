# Input variables for the rds module (PETPLAT-22, PETPLAT-23).
# Spec: docs/technical-spec.md#rds-database and #terraform-modules

variable "project" {
  description = "Project name, used in resource names and tags."
  type        = string
  default     = "petclinic"
}

variable "environment" {
  description = "Deployment environment. Must be dev or prod."
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be either \"dev\" or \"prod\"."
  }
}

variable "subnet_ids" {
  description = "Subnet IDs for the DB subnet group (at least two AZs). Passed from the VPC module."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "RDS DB subnet groups require subnets in at least two Availability Zones."
  }
}

variable "security_group_id" {
  description = "RDS security group ID from the VPC module. Its only ingress is 3306 from the EKS node SG."
  type        = string
}

variable "instance_class" {
  description = "RDS instance class. Default db.t4g.micro (free tier, ARM/Graviton)."
  type        = string
  default     = "db.t4g.micro"
}

variable "db_name" {
  description = "Name of the shared database created at instance creation. All three DB-backed services use it."
  type        = string
  default     = "petclinic"
}

variable "master_username" {
  description = "RDS master username. Stored in the rds-credentials secret."
  type        = string
  default     = "petclinic"
}

variable "allocated_storage" {
  description = "Initial storage in GB."
  type        = number
  default     = 20
}

variable "max_allocated_storage" {
  description = "Storage autoscaling ceiling in GB. Must be greater than allocated_storage for autoscaling to take effect."
  type        = number
  default     = 100
}

variable "multi_az" {
  description = "Multi-AZ deployment. False in both environments (cost optimization for learning)."
  type        = bool
  default     = false
}

variable "backup_retention_period" {
  description = "Automated backup retention in days (0-35). Dev uses 7, prod uses 30."
  type        = number
  default     = 7

  validation {
    condition     = var.backup_retention_period >= 0 && var.backup_retention_period <= 35
    error_message = "backup_retention_period must be between 0 and 35 days."
  }
}

variable "skip_final_snapshot" {
  description = "Skip the final snapshot on destroy. True for dev, false for prod."
  type        = bool
  default     = true
}

variable "deletion_protection" {
  description = "Deletion protection on the DB instance. False in both environments per spec."
  type        = bool
  default     = false
}

variable "secret_recovery_window_in_days" {
  description = "Recovery window for the rds-credentials secret on deletion. 0 forces immediate deletion, 7-30 allows restore."
  type        = number
  default     = 7

  validation {
    condition     = var.secret_recovery_window_in_days == 0 || (var.secret_recovery_window_in_days >= 7 && var.secret_recovery_window_in_days <= 30)
    error_message = "secret_recovery_window_in_days must be 0 or between 7 and 30."
  }
}

variable "tags" {
  description = "Additional tags. Mandatory tags (Project, Environment, ManagedBy) always win."
  type        = map(string)
  default     = {}
}
