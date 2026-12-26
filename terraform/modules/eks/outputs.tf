# Outputs for the eks module (PETPLAT-12, PETPLAT-13, PETPLAT-14, PETPLAT-84).
# Spec: docs/technical-spec.md#module-eks

output "cluster_name" {
  description = "EKS cluster name (petclinic-{env})."
  value       = aws_eks_cluster.this.name
}

output "cluster_arn" {
  description = "EKS cluster ARN."
  value       = aws_eks_cluster.this.arn
}

output "cluster_security_group_id" {
  description = "Security group EKS creates and attaches to control-plane ENIs and managed nodes. Use it for downstream rules (e.g. RDS)."
  value       = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
}

output "cluster_endpoint" {
  description = "EKS API server endpoint."
  value       = aws_eks_cluster.this.endpoint
}

output "cluster_ca_certificate" {
  description = "Base64-encoded cluster CA certificate (public trust anchor, not a secret)."
  value       = aws_eks_cluster.this.certificate_authority[0].data
}

output "oidc_provider_arn" {
  description = "IAM OIDC provider ARN used by IRSA trust policies."
  value       = aws_iam_openid_connect_provider.cluster.arn
}

output "oidc_provider_url" {
  description = "OIDC provider URL (full https issuer URL) of the cluster."
  value       = aws_iam_openid_connect_provider.cluster.url
}

output "node_group_name" {
  description = "Managed node group name (petclinic-{env}-nodes)."
  value       = aws_eks_node_group.this.node_group_name
}

output "node_role_arn" {
  description = "Worker node IAM role ARN."
  value       = aws_iam_role.node.arn
}

output "cluster_role_arn" {
  description = "EKS control plane IAM role ARN."
  value       = aws_iam_role.cluster.arn
}

output "ebs_csi_role_arn" {
  description = "IRSA role ARN for the EBS CSI driver controller service account."
  value       = aws_iam_role.ebs_csi.arn
}

output "kubeconfig_command" {
  description = "Run this to add the cluster to the local kubeconfig (PETPLAT-14)."
  value       = "aws eks update-kubeconfig --name ${aws_eks_cluster.this.name} --region ${data.aws_region.current.name}"
}

output "lb_controller_role_arn" {
  description = "IRSA role ARN for the AWS Load Balancer Controller (kube-system/aws-load-balancer-controller)."
  value       = aws_iam_role.lb_controller.arn
}

output "eso_role_arn" {
  description = "IRSA role ARN for External Secrets Operator (external-secrets/external-secrets-sa). Set as the eks.amazonaws.com/role-arn annotation on the ServiceAccount."
  value       = aws_iam_role.eso.arn
}
