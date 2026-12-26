#!/usr/bin/env bash
set -euo pipefail

#
# install-external-secrets.sh — Install External Secrets Operator on EKS (PETPLAT-34).
#
#   1. kubectl apply --server-side the pinned CRD bundle (deploy/crds/bundle.yaml).
#   2. Render the pinned chart with `helm template` (installCRDs=false) and kubectl apply it
#      into the external-secrets namespace. The chart is only used to render manifests; the
#      cluster changes are made with kubectl.
#   3. Apply the external-secrets-sa ServiceAccount (IRSA annotation, PETPLAT-37) and the
#      aws-secrets-manager ClusterSecretStore.
#
# Safe to re-run. Does NOT create ExternalSecret CRs; those are applied per namespace with
# envsubst (see docs/secrets-operations.md).
#
# Spec: docs/technical-spec.md#secrets-management and #irsa-roles
#
# Usage:
#   ./scripts/install-external-secrets.sh --env dev
#   ./scripts/install-external-secrets.sh --role-arn arn:aws:iam::123456789012:role/petclinic-dev-eso-role
#
# Requires: kubectl (cluster context set, see `terraform output eks_kubeconfig_command`),
#           helm 3.x (rendering only), envsubst (gettext), and for --env mode: terraform.

# Pinned ESO version. CRD bundle tag, app image and chart version must move together.
# Chart 3.0.0 has appVersion v3.0.0.
ESO_VERSION="${ESO_VERSION:-v3.0.0}"
ESO_CHART_VERSION="${ESO_CHART_VERSION:-3.0.0}"
CHART_REPO_NAME="external-secrets"
CHART_REPO_URL="https://charts.external-secrets.io"
NAMESPACE="external-secrets"
CRD_BUNDLE_URL="https://raw.githubusercontent.com/external-secrets/external-secrets/${ESO_VERSION}/deploy/crds/bundle.yaml"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SECRETS_DIR="${REPO_ROOT}/k8s/base/external-secrets"

ENV_NAME=""
ROLE_ARN=""

usage() {
  cat <<EOF
Usage: $0 [--env dev|prod] [--role-arn <arn>]

  --env        Read the ESO IRSA role ARN from terraform output in terraform/environments/<env>.
  --role-arn   ESO IRSA role ARN. Overrides --env output.
  -h, --help   Show this help.

Environment:
  ESO_VERSION        Override the pinned ESO version (default: ${ESO_VERSION}).
  ESO_CHART_VERSION  Override the pinned chart version (default: ${ESO_CHART_VERSION}).

Requires: kubectl, helm 3.x, envsubst. --env also needs terraform.
EOF
  exit "${1:-0}"
}

die() {
  echo "error: $*" >&2
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env)      [[ $# -ge 2 ]] || die "--env needs a value"; ENV_NAME="$2"; shift 2 ;;
    --role-arn) [[ $# -ge 2 ]] || die "--role-arn needs a value"; ROLE_ARN="$2"; shift 2 ;;
    -h|--help)  usage 0 ;;
    *)          echo "unknown argument: $1" >&2; usage 1 ;;
  esac
done

for tool in kubectl helm envsubst; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool not found on PATH"
done

if [[ -n "$ENV_NAME" ]]; then
  [[ "$ENV_NAME" == "dev" || "$ENV_NAME" == "prod" ]] || die "--env must be dev or prod"
  command -v terraform >/dev/null 2>&1 || die "terraform not found (needed for --env)"
  if [[ -z "$ROLE_ARN" ]]; then
    ROLE_ARN="$(terraform -chdir="${REPO_ROOT}/terraform/environments/${ENV_NAME}" output -raw eso_role_arn)"
  fi
fi

[[ -n "$ROLE_ARN" ]] || die "no IRSA role ARN: pass --env or --role-arn"
[[ "$ROLE_ARN" == arn:aws:iam::*:role/* ]] || die "role ARN does not look like an IAM role ARN: $ROLE_ARN"

export ESO_ROLE_ARN="$ROLE_ARN"

echo "==> Applying ESO CRDs (${ESO_VERSION})"
kubectl apply --server-side --force-conflicts -f "$CRD_BUNDLE_URL"

echo "==> Applying namespace ${NAMESPACE}"
kubectl apply -f "${SECRETS_DIR}/namespace.yaml"

echo "==> Rendering and applying ESO controller (chart ${ESO_CHART_VERSION})"
helm repo add "$CHART_REPO_NAME" "$CHART_REPO_URL" >/dev/null 2>&1 || true
helm repo update "$CHART_REPO_NAME" >/dev/null
helm template external-secrets "${CHART_REPO_NAME}/external-secrets" \
  --version "$ESO_CHART_VERSION" \
  --namespace "$NAMESPACE" \
  --set installCRDs=false \
  | kubectl apply --server-side --force-conflicts -n "$NAMESPACE" -f -

echo "==> Applying ServiceAccount with IRSA annotation"
envsubst '${ESO_ROLE_ARN}' < "${SECRETS_DIR}/external-secrets-sa.yaml" | kubectl apply -f -

echo "==> Waiting for ESO controller, cert controller and webhook"
# The webhook validates ClusterSecretStore and ExternalSecret writes. Its CA is injected by
# the cert controller, so wait for both before applying the store.
kubectl rollout status deployment/external-secrets -n "$NAMESPACE" --timeout=180s
kubectl rollout status deployment/external-secrets-cert-controller -n "$NAMESPACE" --timeout=180s
kubectl rollout status deployment/external-secrets-webhook -n "$NAMESPACE" --timeout=180s

echo "==> Applying ClusterSecretStore"
kubectl apply -f "${SECRETS_DIR}/cluster-secret-store.yaml"

echo "==> Done. Verify with: kubectl get clustersecretstore aws-secrets-manager"
