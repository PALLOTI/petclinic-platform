# DNS module (PETPLAT-28 certificate + zone lookup, PETPLAT-31 ALB alias).
# Spec: docs/technical-spec.md#dns-and-ingress and #module-dns
#
# Hosted zone: NOT created here. The public zone was created manually and the
# domain's nameservers are delegated to it at Namecheap. Creating or destroying
# it from Terraform would break that delegation, so it is only looked up.
# Namecheap delegation is a manual step and is not managed by Terraform.
#
# ALB record: the ALB is created by the AWS Load Balancer Controller after the
# Ingress is applied, so its DNS name is unknown at plan time. We chose a
# data "aws_lb" lookup by a fixed name (set via the load-balancer-name annotation
# on the Ingress) over ExternalDNS. This keeps DNS in Terraform, avoids an extra
# controller with its own IAM role, and matches the spec's "A record (alias)".
# The record is gated by create_alb_record so the first apply works before the
# ALB exists.

locals {
  common_tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
  }

  # Caller tags first so the mandatory tags above always win.
  tags = merge(var.tags, local.common_tags)

  # Route 53 returns the zone name with a trailing dot ("example.com.").
  zone_name = trimsuffix(data.aws_route53_zone.this.name, ".")
}

# ---------------------------------------------------------------------------
# Hosted zone lookup (existing zone, not managed)
# ---------------------------------------------------------------------------

data "aws_route53_zone" "this" {
  zone_id      = var.hosted_zone_id
  private_zone = false
}

# ---------------------------------------------------------------------------
# ACM certificate (DNS validation, eu-central-1)
#
# One certificate per environment, for that environment's exact hostname. The
# spec's shared wildcard *.{domain} was dropped: dev and prod are in the same
# zone, so both would write the same validation CNAME, and destroying one
# environment would delete the record the other needs for renewal. Per-env
# names keep validation records and blast radius separate. Deviation recorded
# in docs/technical-spec.md.
# ---------------------------------------------------------------------------

resource "aws_acm_certificate" "this" {
  domain_name       = var.app_hostname
  validation_method = "DNS"

  tags = merge(local.tags, { Name = "${var.project}-${var.environment}-cert" })

  lifecycle {
    create_before_destroy = true

    precondition {
      condition     = endswith(var.app_hostname, ".${local.zone_name}")
      error_message = "app_hostname must be inside the hosted zone domain (${local.zone_name})."
    }
  }
}

# DNS validation records, written into the looked-up zone. No allow_overwrite:
# a name collision with another stack should fail the apply, not silently
# replace that stack's record.
resource "aws_route53_record" "cert_validation" {
  for_each = {
    for dvo in aws_acm_certificate.this.domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      record = dvo.resource_record_value
      type   = dvo.resource_record_type
    }
  }

  zone_id = data.aws_route53_zone.this.zone_id
  name    = each.value.name
  type    = each.value.type
  ttl     = 60
  records = [each.value.record]
}

# NOTE: this resource WAITS for ACM to see the validation records publicly.
# It will not complete until the Namecheap nameservers point at the hosted zone
# (delegation live). Until then the apply waits, then fails at the timeout below.
# Apply after delegation has propagated.
resource "aws_acm_certificate_validation" "this" {
  certificate_arn         = aws_acm_certificate.this.arn
  validation_record_fqdns = [for r in aws_route53_record.cert_validation : r.fqdn]

  timeouts {
    create = "30m"
  }
}

# ---------------------------------------------------------------------------
# ALB alias record (PETPLAT-31)
# ---------------------------------------------------------------------------

data "aws_lb" "app" {
  count = var.create_alb_record ? 1 : 0

  name = var.alb_name

  lifecycle {
    precondition {
      condition     = var.alb_name != ""
      error_message = "alb_name must be set when create_alb_record = true (it must match the ingress load-balancer-name annotation)."
    }
  }
}

resource "aws_route53_record" "app" {
  count = var.create_alb_record ? 1 : 0

  zone_id = data.aws_route53_zone.this.zone_id
  name    = var.app_hostname
  type    = "A"

  alias {
    name                   = data.aws_lb.app[0].dns_name
    zone_id                = data.aws_lb.app[0].zone_id # the ALB's own hosted zone ID, for the alias
    evaluate_target_health = true
  }
}
