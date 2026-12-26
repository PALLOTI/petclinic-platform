# Outputs for the dns module (PETPLAT-28, PETPLAT-31).
# Spec: docs/technical-spec.md#module-dns

output "zone_id" {
  description = "ID of the existing Route 53 hosted zone (looked up, not managed)."
  value       = data.aws_route53_zone.this.zone_id
}

output "zone_name" {
  description = "Domain name of the hosted zone, without trailing dot."
  value       = local.zone_name
}

output "zone_name_servers" {
  description = "Nameservers of the hosted zone. Should match the Namecheap delegation."
  value       = data.aws_route53_zone.this.name_servers
}

output "certificate_arn" {
  description = "ARN of the validated ACM certificate for this environment's hostname (eu-central-1). Use in the ingress certificate-arn annotation."
  value       = aws_acm_certificate_validation.this.certificate_arn
}

output "app_hostname" {
  description = "Hostname of this environment's app (A record alias to the ALB once create_alb_record = true)."
  value       = var.app_hostname
}
