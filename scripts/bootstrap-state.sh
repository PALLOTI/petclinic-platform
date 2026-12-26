#!/usr/bin/env bash
# =============================================================================
# bootstrap-state.sh — one-time provisioning of the Terraform remote state backend
# =============================================================================
# Creates the resources that Terraform itself stores its state in:
#   - S3 bucket  petclinic-terraform-state-<account-id>
#       * versioning enabled (state history / recovery)
#       * default encryption AES256 (SSE-S3)
#       * all four Block Public Access settings enabled
#   - DynamoDB table petclinic-terraform-locks (partition key LockID, String)
#
# Why a script and not Terraform? The state bucket must exist BEFORE
# `terraform init` can use it, so it cannot be managed by the state it stores
# (chicken-and-egg). This script is run once per AWS account.
#
# Idempotent: every step checks the current state first, so re-running the
# script after a successful run changes nothing and exits 0.
#
# Usage:
#   ./scripts/bootstrap-state.sh                  # region defaults to eu-central-1
#   ./scripts/bootstrap-state.sh --region eu-central-1
#   ./scripts/bootstrap-state.sh --help
#
# Requires: AWS CLI v2 with credentials for the target account (e.g. SSO or
# an IAM user session). No credentials are stored or written by this script.
# =============================================================================

set -euo pipefail

# ---- Defaults and constants -------------------------------------------------
REGION="eu-central-1"            # Spec: General Project Parameters
PROJECT="petclinic"
TABLE_NAME="petclinic-terraform-locks"   # Spec: Terraform State Backend
TAG_ENVIRONMENT="shared"         # State infra serves dev AND prod
TAG_MANAGED_BY="bootstrap-script" # Created outside Terraform by design

# ---- Helpers ----------------------------------------------------------------
log()  { printf '[bootstrap-state] %s\n' "$*"; }
die()  { printf '[bootstrap-state] ERROR: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Usage:
  ./scripts/bootstrap-state.sh [--region <region>]

Options:
  --region <region>   AWS region for the bucket and table (default: eu-central-1)
  -h, --help          Show this help and exit
EOF
}

# ---- Argument parsing -------------------------------------------------------
while [[ $# -gt 0 ]]; do
  case "$1" in
    --region)
      [[ $# -ge 2 && -n "$2" ]] || die "--region requires a value"
      REGION="$2"
      shift 2
      ;;
    --region=*)
      REGION="${1#--region=}"
      [[ -n "$REGION" ]] || die "--region requires a value"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "unknown argument: $1 (see --help)"
      ;;
  esac
done

# ---- Preflight --------------------------------------------------------------
command -v aws >/dev/null 2>&1 || die "AWS CLI not found on PATH"

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)" \
  || die "could not authenticate to AWS (check credentials / profile)"
[[ "$ACCOUNT_ID" =~ ^[0-9]{12}$ ]] || die "unexpected account id: '$ACCOUNT_ID'"

BUCKET_NAME="${PROJECT}-terraform-state-${ACCOUNT_ID}"
log "account=${ACCOUNT_ID} region=${REGION}"
log "bucket=${BUCKET_NAME} table=${TABLE_NAME}"

# ---- S3 bucket --------------------------------------------------------------
if aws s3api head-bucket --bucket "$BUCKET_NAME" >/dev/null 2>&1; then
  log "S3 bucket already exists — skipping create"
else
  log "creating S3 bucket ${BUCKET_NAME}"
  # us-east-1 is the only region that must NOT send a LocationConstraint.
  if [[ "$REGION" == "us-east-1" ]]; then
    create_out="$(aws s3api create-bucket --bucket "$BUCKET_NAME" --region "$REGION" 2>&1)" || {
      if grep -q "BucketAlreadyOwnedByYou" <<<"$create_out"; then
        log "bucket was created concurrently — continuing"
      else
        die "create-bucket failed: $create_out"
      fi
    }
  else
    create_out="$(aws s3api create-bucket --bucket "$BUCKET_NAME" --region "$REGION" \
      --create-bucket-configuration "LocationConstraint=${REGION}" 2>&1)" || {
      if grep -q "BucketAlreadyOwnedByYou" <<<"$create_out"; then
        log "bucket was created concurrently — continuing"
      else
        die "create-bucket failed: $create_out"
      fi
    }
  fi
fi

log "enabling versioning"
aws s3api put-bucket-versioning \
  --bucket "$BUCKET_NAME" \
  --versioning-configuration Status=Enabled

log "enabling default encryption (AES256)"
aws s3api put-bucket-encryption \
  --bucket "$BUCKET_NAME" \
  --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"},"BucketKeyEnabled":false}]}'

log "blocking all public access"
aws s3api put-public-access-block \
  --bucket "$BUCKET_NAME" \
  --public-access-block-configuration \
  "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"

# ---- DynamoDB lock table ----------------------------------------------------
if aws dynamodb describe-table --table-name "$TABLE_NAME" --region "$REGION" >/dev/null 2>&1; then
  log "DynamoDB table already exists — skipping create"
else
  log "creating DynamoDB table ${TABLE_NAME}"
  aws dynamodb create-table \
    --region "$REGION" \
    --table-name "$TABLE_NAME" \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST \
    --tags "Key=Project,Value=${PROJECT}" "Key=Environment,Value=${TAG_ENVIRONMENT}" "Key=ManagedBy,Value=${TAG_MANAGED_BY}" \
    >/dev/null
fi

log "waiting for table to become ACTIVE"
aws dynamodb wait table-exists --region "$REGION" --table-name "$TABLE_NAME"

# ---- Verification -----------------------------------------------------------
log "verifying bucket settings"
versioning="$(aws s3api get-bucket-versioning --bucket "$BUCKET_NAME" --query Status --output text)"
[[ "$versioning" == "Enabled" ]] || die "versioning is '$versioning', expected Enabled"

public_block="$(aws s3api get-public-access-block --bucket "$BUCKET_NAME" \
  --query 'PublicAccessBlockConfiguration.[BlockPublicAcls,IgnorePublicAcls,BlockPublicPolicy,RestrictPublicBuckets]' \
  --output text)"
[[ "$(echo "$public_block" | tr '\t' '\n' | grep -c '^True$')" -eq 4 ]] \
  || die "public access block is not fully enabled: $public_block"

log "done."
log "Next: terraform init -backend-config=\"bucket=${BUCKET_NAME}\" -backend-config=\"dynamodb_table=${TABLE_NAME}\" -backend-config=\"region=${REGION}\""
log "      (run inside terraform/environments/dev or prod)"
