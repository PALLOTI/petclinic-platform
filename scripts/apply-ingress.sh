#!/usr/bin/env bash
set -euo pipefail

#
# apply-ingress.sh: render and apply k8s/base/ingress/ingress.yaml (PETPLAT-30).
#
# Reads the values from Terraform outputs, refuses to continue if any is empty,
# creates the namespace if needed, then applies the rendered ingress. Safe to re-run.
#
# Usage:
#   ./scripts/apply-ingress.sh --env dev
#   ./scripts/apply-ingress.sh --env dev --dry-run     # print the rendered YAML only
#
# Requires: kubectl, terraform, envsubst (apt-get install gettext-base).

ENV_NAME="dev"
DRY_RUN=false

die() { echo "error: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env)     ENV_NAME="${2:?--env requires a value}"; shift 2 ;;
    --dry-run) DRY_RUN=true; shift ;;
    *)         die "unknown argument: $1 (usage: $0 [--env dev|prod] [--dry-run])" ;;
  esac
done

case "$ENV_NAME" in dev|prod) ;; *) die "--env must be dev or prod" ;; esac

for tool in kubectl terraform envsubst; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool not found in PATH"
done

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TF_DIR="${REPO_ROOT}/terraform/environments/${ENV_NAME}"
TEMPLATE="${REPO_ROOT}/k8s/base/ingress/ingress.yaml"

[[ -d "$TF_DIR" ]]    || die "no such environment directory: ${TF_DIR}"
[[ -f "$TEMPLATE" ]]  || die "template not found: ${TEMPLATE}"

tf_output() {
  local value
  value="$(terraform -chdir="$TF_DIR" output -raw "$1" 2>/dev/null)" \
    || die "terraform output '$1' is missing. Run terraform apply in ${TF_DIR} first."
  [[ -n "$value" ]] || die "terraform output '$1' is empty."
  echo "$value"
}

# Derived by convention. They must match the namespace the services run in and
# alb_name in terraform.tfvars. Override by exporting them before running.
NAMESPACE="${NAMESPACE:-petclinic-${ENV_NAME}}"
ALB_NAME="${ALB_NAME:-petclinic-${ENV_NAME}-alb}"

APP_HOSTNAME="$(tf_output dns_app_hostname)"
ACM_CERTIFICATE_ARN="$(tf_output dns_certificate_arn)"
ALB_SECURITY_GROUP_ID="$(tf_output alb_sg_id)"

export NAMESPACE ALB_NAME APP_HOSTNAME ACM_CERTIFICATE_ARN ALB_SECURITY_GROUP_ID

echo "Namespace:       ${NAMESPACE}" >&2
echo "ALB name:        ${ALB_NAME}" >&2
echo "Hostname:        ${APP_HOSTNAME}" >&2
echo "Certificate:     ${ACM_CERTIFICATE_ARN}" >&2
echo "ALB SG:          ${ALB_SECURITY_GROUP_ID}" >&2
echo >&2

RENDERED="$(envsubst '${NAMESPACE} ${APP_HOSTNAME} ${ACM_CERTIFICATE_ARN} ${ALB_SECURITY_GROUP_ID} ${ALB_NAME}' < "$TEMPLATE")"

# Anything still containing ${ means a placeholder was missed.
if grep -qF '${' <<<"$RENDERED"; then
  die "rendered manifest still contains unreplaced \${...} placeholders."
fi

if $DRY_RUN; then
  echo "$RENDERED"
  exit 0
fi

echo "Checking kubectl connectivity..." >&2
kubectl get --raw=/readyz --request-timeout=15s >/dev/null 2>&1 \
  || die "cannot reach the Kubernetes API. Your IP may have changed: compare curl -s https://checkip.amazonaws.com with eks_public_access_cidrs, and run aws eks update-kubeconfig if the cluster was rebuilt."

# Idempotent namespace creation.
kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f - >&2

echo "$RENDERED" | kubectl apply -f -
echo >&2
kubectl get ingress -n "$NAMESPACE"
echo >&2
echo "The ALB takes a few minutes. Watch with: kubectl get ingress -n ${NAMESPACE} -w" >&2