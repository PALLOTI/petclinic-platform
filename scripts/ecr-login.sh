#!/usr/bin/env bash
set -euo pipefail

#
# ecr-login.sh — Authenticate Docker to the petclinic ECR private registry (PETPLAT-21).
#
# Resolves the AWS account ID from the active credentials, then pipes a fresh
# ECR password into `docker login`. Works on macOS and Linux (POSIX bash only).
#
# Spec: docs/technical-spec.md#ecr-container-registry
#
# Usage:
#   ./scripts/ecr-login.sh                    # region eu-central-1
#   ./scripts/ecr-login.sh --region us-east-1
#

REGION="eu-central-1"

usage() {
  cat <<EOF
Usage: $0 [--region <aws-region>]

  --region   AWS region of the ECR registry (default: eu-central-1)
  -h, --help Show this help

Requires: aws CLI (authenticated), docker.
EOF
  exit "${1:-0}"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --region)
      [[ $# -ge 2 && -n "$2" ]] || { echo "error: --region requires a value" >&2; usage 1; }
      REGION="$2"
      shift 2
      ;;
    -h|--help)
      usage 0
      ;;
    *)
      echo "error: unknown argument: $1" >&2
      usage 1
      ;;
  esac
done

for cmd in aws docker; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "error: '$cmd' not found on PATH" >&2
    exit 1
  fi
done

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
REGISTRY="${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com"

echo "Logging Docker in to ${REGISTRY} ..."
aws ecr get-login-password --region "${REGION}" \
  | docker login --username AWS --password-stdin "${REGISTRY}"

echo "ECR login succeeded: ${REGISTRY}"
