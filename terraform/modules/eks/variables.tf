# Input variables for the eks module (PETPLAT-12, PETPLAT-13, PETPLAT-14, PETPLAT-84).
# Spec: docs/technical-spec.md#eks-cluster and #module-eks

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

variable "cluster_version" {
  description = "Kubernetes version for the EKS control plane. Must be 1.29 or newer (PETPLAT-12). Default 1.35 is in AWS standard support; 1.29 is no longer offered for new clusters."
  type        = string
  default     = "1.35"

  validation {
    condition     = can(regex("^1\\.(29|[3-9][0-9])$", var.cluster_version))
    error_message = "cluster_version must be 1.29 or newer, in the form \"1.NN\"."
  }
}

variable "subnet_ids" {
  description = "Subnet IDs for the EKS control plane and managed nodes (public subnets, all-public design, ADR-0001). At least two AZs are required."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "subnet_ids must contain at least two subnets in different AZs."
  }
}

variable "cluster_sg_id" {
  description = "Security group ID attached to the EKS control plane (from the vpc module)."
  type        = string
}

variable "node_sg_id" {
  description = "Security group ID attached to the worker nodes via the launch template (from the vpc module)."
  type        = string
}

variable "public_access_cidrs" {
  description = "CIDR blocks allowed to reach the public EKS API endpoint. Must be restricted (e.g. the operator's /32). 0.0.0.0/0 is rejected. Authentication still requires IAM."
  type        = list(string)

  validation {
    condition = length(var.public_access_cidrs) > 0 && alltrue([
      for c in var.public_access_cidrs : can(cidrhost(c, 0)) && tonumber(split("/", c)[1]) >= 8
    ])
    error_message = "public_access_cidrs must be non-empty, valid CIDRs, each with prefix length /8 or narrower. Rejects 0.0.0.0/0, ::/0 and any broad block. Use the operator's public IP as a /32."
  }
}

variable "admin_principal_arns" {
  description = "IAM principal ARNs (users or roles) granted cluster admin via EKS access entries (PETPLAT-14). The Terraform-running principal is already bootstrapped as admin."
  type        = list(string)
  default     = []
}

variable "node_instance_types" {
  description = "EC2 instance types for the managed node group (ARM64/Graviton)."
  type        = list(string)
  default     = ["t4g.small"]
}

variable "node_ami_type" {
  description = "AMI type for managed nodes. AL2_ARM_64 is not available for 1.33+, so the default is Amazon Linux 2023 ARM64."
  type        = string
  default     = "AL2023_ARM_64_STANDARD"
}

variable "node_min_size" {
  description = "Minimum node count in the managed node group."
  type        = number
  default     = 2
}

variable "node_max_size" {
  description = "Maximum node count in the managed node group."
  type        = number
  default     = 4
}

variable "node_desired_size" {
  description = "Desired node count in the managed node group."
  type        = number
  default     = 2
}

variable "node_disk_size" {
  description = "Root EBS volume size per node in GB (encrypted gp3). 20 GB fits the 30 GB EBS free tier."
  type        = number
  default     = 20
}

variable "node_labels" {
  description = "Extra Kubernetes labels on nodes. environment and managed-by are always added."
  type        = map(string)
  default     = {}
}

variable "node_taints" {
  description = "Kubernetes taints applied to nodes."
  type = list(object({
    key    = string
    value  = optional(string)
    effect = string
  }))
  default = []

  validation {
    condition     = alltrue([for t in var.node_taints : contains(["NO_SCHEDULE", "NO_EXECUTE", "PREFER_NO_SCHEDULE"], t.effect)])
    error_message = "Each taint effect must be NO_SCHEDULE, NO_EXECUTE or PREFER_NO_SCHEDULE."
  }
}

variable "addon_versions" {
  description = "Pinned EKS managed add-on versions (PETPLAT-84). Never 'latest'. Upgrade deliberately; see docs/eks-operations.md. Defaults are the AWS default versions for Kubernetes 1.35 in eu-central-1."
  type        = map(string)
  default = {
    "coredns"            = "v1.13.2-eksbuild.82"
    "kube-proxy"         = "v1.35.3-eksbuild.75"
    "vpc-cni"            = "v1.23.3-eksbuild.2"
    "aws-ebs-csi-driver" = "v1.69.0-eksbuild.1"
  }

  validation {
    condition = alltrue([
      for k in ["coredns", "kube-proxy", "vpc-cni", "aws-ebs-csi-driver"] :
      contains(keys(var.addon_versions), k) && can(regex("^v[0-9]", var.addon_versions[k]))
    ])
    error_message = "addon_versions must pin coredns, kube-proxy, vpc-cni and aws-ebs-csi-driver to explicit versions (e.g. v1.13.2-eksbuild.82)."
  }
}

variable "tags" {
  description = "Additional tags merged onto every resource in the module."
  type        = map(string)
  default     = {}
}
