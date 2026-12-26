#!/usr/bin/env bash
set -euo pipefail

#
# install-lb-controller.sh — Install the AWS Load Balancer Controller on EKS (PETPLAT-29).
#
# Applies the CRDs shipped with the pinned chart, then runs
# `helm upgrade --install` in kube-system. Safe to re-run.
#
# Values come from Terraform outputs of an environment (--env), or from flags.
# Flags override Terraform outputs.
#
# Spec: docs/technical-spec.md#dns-and-ingress and #irsa-roles
#
# Usage:
#   ./scripts/install-lb-controller.sh --env dev
#   ./scripts/install-lb-controller.sh --cluster-name petclinic-dev --region eu-central-1 \
#       --vpc-id vpc-xxxx --role-arn arn:aws:iam::123456789012:role/petclinic-dev-lb-controller-role
#
# Requires: kubectl, helm (3.x), and for --env mode: terraform, initialised backend.

# Pinned chart version. Chart 3.8.0 = controller v3.8.0. The IAM policy in
# terraform/modules/eks/policies/ is the upstream v3.8.0 policy. Change both together.
LB_CHART_VERSION="${LB_CHART_VERSION:-3.8.0}"
CHART_REPO_NAME="eks"
CHART_REPO_URL="https://aws.github.io/eks-charts"
RELEASE_NAME="aws-load-balancer-controller"
NAMESPACE="kube-system"
SERVICE_ACCOUNT="aws-load-balancer-controller"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

ENV_NAME=""
CLUSTER_NAME=""
REGION=""
VPC_ID=""
ROLE_ARN=""

usage() {
  cat <<EOF
Usage: $0 [--env dev|prod] [--cluster-name <name>] [--region <region>] [--vpc-id <id>] [--role-arn <arn>]

  --env           Read cluster name, VPC ID and IRSA role ARN from terraform output
                  in terraform/environments/<env>.
  --cluster-name  EKS cluster name (e.g. petclinic-dev). Overrides --env output.
  --region        AWS region (e.g. eu-central-1). Falls back to \$AWS_REGION.
  --vpc-id        VPC ID the controller runs in. Overrides --env output.
  --role-arn      IRSA role ARN for the controller. Overrides --env output.
  -h, --help      Show this help.

Environment:
  LB_CHART_VERSION  Override the pinned chart version (default: ${LB_CHART_VERSION}).

Requires: kubectl, helm 3.x. --env also needs terraform.
EOF
  exit "${1:-0}"
}

die() {
  echo "error: $*" >&2
  exit 1
}

require_arg() {
  [[ $# -ge 2 && -n "$2" ]] || { echo "error: $1 requires a value" >&2; usage 1; }
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env)          require_arg "$@"; ENV_NAME="$2"; shift 2 ;;
    --cluster-name) require_arg "$@"; CLUSTER_NAME="$2"; shift 2 ;;
    --region)       require_arg "$@"; REGION="$2"; shift 2 ;;
    --vpc-id)       require_arg "$@"; VPC_ID="$2"; shift 2 ;;
    --role-arn)     require_arg "$@"; ROLE_ARN="$2"; shift 2 ;;
    -h|--help)      usage 0 ;;
    *)              echo "error: unknown argument: $1" >&2; usage 1 ;;
  esac
done

# --- Tooling -----------------------------------------------------------------

for tool in kubectl helm; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool not found in PATH"
done

# --- Values from Terraform (only for values not given as flags) --------------

if [[ -n "$ENV_NAME" ]]; then
  case "$ENV_NAME" in
    dev|prod) ;;
    *) die "--env must be dev or prod" ;;
  esac
  command -v terraform >/dev/null 2>&1 || die "terraform not found in PATH (needed for --env)"

  TF_DIR="${REPO_ROOT}/terraform/environments/${ENV_NAME}"
  [[ -d "$TF_DIR" ]] || die "no such environment directory: ${TF_DIR}"

  tf_output() {
    terraform -chdir="$TF_DIR" output -raw "$1" 2>/dev/null \
      || die "terraform output '$1' is missing. Run terraform apply in ${TF_DIR} first (or pass the value as a flag)."
  }

  [[ -n "$CLUSTER_NAME" ]] || CLUSTER_NAME="$(tf_output eks_cluster_name)"
  [[ -n "$VPC_ID" ]]       || VPC_ID="$(tf_output vpc_id)"
  [[ -n "$ROLE_ARN" ]]     || ROLE_ARN="$(tf_output eks_lb_controller_role_arn)"
fi

[[ -n "$REGION" ]] || REGION="${AWS_REGION:-}"

[[ -n "$CLUSTER_NAME" ]] || die "cluster name unknown. Use --env or --cluster-name."
[[ -n "$REGION" ]]       || die "region unknown. Use --region or set AWS_REGION."
[[ -n "$VPC_ID" ]]       || die "VPC ID unknown. Use --env or --vpc-id."
[[ -n "$ROLE_ARN" ]]     || die "IRSA role ARN unknown. Use --env or --role-arn."
[[ "$ROLE_ARN" == arn:aws:iam::*:role/* ]] || die "--role-arn does not look like an IAM role ARN: ${ROLE_ARN}"

echo "Cluster:   ${CLUSTER_NAME}"
echo "Region:    ${REGION}"
echo "VPC:       ${VPC_ID}"
echo "Role ARN:  ${ROLE_ARN}"
echo "Chart:     ${CHART_REPO_NAME}/aws-load-balancer-controller ${LB_CHART_VERSION}"
echo

# --- Cluster connectivity -----------------------------------------------------

echo "Checking kubectl connectivity..."
if ! kubectl get --raw=/readyz --request-timeout=15s >/dev/null 2>&1; then
  cat >&2 <<EOF
error: cannot reach the Kubernetes API for the current kubectl context.

Likely causes:
  1. Your public IP changed. The EKS public endpoint only allows eks_public_access_cidrs.
     Check your IP (curl -s https://checkip.amazonaws.com) and update
     terraform.tfvars, then terraform apply a saved plan.
  2. kubeconfig does not point at ${CLUSTER_NAME}. Run:
       aws eks update-kubeconfig --name ${CLUSTER_NAME} --region ${REGION}
  3. Your IAM principal is not an EKS access entry (cluster_admin_principal_arns).
EOF
  exit 1
fi
echo "kubectl connectivity OK ($(kubectl config current-context))."
echo

# --- CRDs (pinned to the chart version) ---------------------------------------
# helm install would install these itself, but --skip-crds below keeps this
# step explicit. kubectl apply is idempotent, so re-runs are safe.

echo "Applying CRDs for chart ${LB_CHART_VERSION}..."
helm repo add "$CHART_REPO_NAME" "$CHART_REPO_URL" --force-update >/dev/null
helm repo update "$CHART_REPO_NAME" >/dev/null
helm show crds "${CHART_REPO_NAME}/aws-load-balancer-controller" --version "$LB_CHART_VERSION" \
  | kubectl apply --server-side --force-conflicts -f -
echo

# --- Controller ----------------------------------------------------------------

echo "Installing the controller (helm upgrade --install)..."
helm upgrade --install "$RELEASE_NAME" "${CHART_REPO_NAME}/aws-load-balancer-controller" \
  --namespace "$NAMESPACE" \
  --version "$LB_CHART_VERSION" \
  --skip-crds \
  --set clusterName="$CLUSTER_NAME" \
  --set region="$REGION" \
  --set vpcId="$VPC_ID" \
  --set serviceAccount.create=true \
  --set serviceAccount.name="$SERVICE_ACCOUNT" \
  --set-string "serviceAccount.annotations.eks\.amazonaws\.com/role-arn=${ROLE_ARN}" \
  --wait \
  --timeout 5m
echo

# --- Verify --------------------------------------------------------------------

echo "Waiting for the deployment to become ready..."
kubectl -n "$NAMESPACE" rollout status "deployment/${RELEASE_NAME}" --timeout=180s

echo
kubectl -n "$NAMESPACE" get deployment "$RELEASE_NAME"
if kubectl get ingressclass alb >/dev/null 2>&1; then
  echo "IngressClass 'alb' present."
else
  echo "warning: IngressClass 'alb' not found. Check the chart's createIngressClassResource value." >&2
fi

echo
echo "Done. Next: render and apply k8s/base/ingress/ingress.yaml (see its header)."
