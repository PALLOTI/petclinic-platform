#!/usr/bin/env bash
set -euo pipefail

#
# build-push-ecr.sh — Build the 8 petclinic service images for linux/arm64 and push
# them to ECR (PETPLAT-85, initial manual push).
#
# Two-step build, by design:
#   1. Maven builds the executable JARs only (no `-P buildDocker` profile — that
#      profile runs `docker build` for linux/amd64 and --load, which is not used here).
#   2. `docker buildx build --platform linux/arm64 --push` builds each image from the
#      app repo's docker/Dockerfile and pushes it straight to ECR.
#
# EKS nodes are Graviton (ARM64), so every image MUST be linux/arm64.
#
# Spec: docs/technical-spec.md#docker-build and #ecr-container-registry
#
# Usage:
#   ./scripts/build-push-ecr.sh --env dev --tag v1.0.0
#   ./scripts/build-push-ecr.sh --env dev --tag v1.0.0 --skip-maven   # reuse existing JARs
#
# Options:
#   --env <dev|prod>        Target environment (default: dev)
#   --tag <tag>             Image tag (default: v1.0.0). Never `latest`.
#   --region <region>       ECR region (default: eu-central-1)
#   --app-repo <path>       Path to spring-petclinic-microservices
#                           (default: ../spring-petclinic-microservices, or $APP_REPO)
#   --skip-maven            Do not run the Maven build; use the JARs already in target/
#   -h, --help              Show this help
#

ENV_NAME="dev"
TAG="v1.0.0"
REGION="eu-central-1"
APP_REPO="${APP_REPO:-}"
SKIP_MAVEN=false

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PLATFORM_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

# service name -> EXPOSED_PORT (spec: Service Inventory; NOT the pom.xml docker.image.exposed.port)
SERVICES=(
  "config-server:8888"
  "discovery-server:8761"
  "api-gateway:8080"
  "customers-service:8081"
  "visits-service:8082"
  "vets-service:8083"
  "genai-service:8084"
  "admin-server:9090"
)

usage() {
  sed -n '3,30p' "$0" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

die() { echo "error: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env)        [[ $# -ge 2 ]] || die "--env requires a value"; ENV_NAME="$2"; shift 2 ;;
    --tag)        [[ $# -ge 2 ]] || die "--tag requires a value"; TAG="$2"; shift 2 ;;
    --region)     [[ $# -ge 2 ]] || die "--region requires a value"; REGION="$2"; shift 2 ;;
    --app-repo)   [[ $# -ge 2 ]] || die "--app-repo requires a value"; APP_REPO="$2"; shift 2 ;;
    --skip-maven) SKIP_MAVEN=true; shift ;;
    -h|--help)    usage 0 ;;
    *)            echo "error: unknown argument: $1" >&2; usage 1 ;;
  esac
done

[[ "$ENV_NAME" == "dev" || "$ENV_NAME" == "prod" ]] || die "--env must be dev or prod"
[[ -n "$TAG" && "$TAG" != "latest" ]] || die "--tag must be set and must not be 'latest'"

APP_REPO="${APP_REPO:-${PLATFORM_ROOT}/../spring-petclinic-microservices}"
APP_REPO="$(cd "$APP_REPO" 2>/dev/null && pwd)" || die "app repo not found (use --app-repo)"
DOCKERFILE="${APP_REPO}/docker/Dockerfile"
[[ -f "$DOCKERFILE" ]] || die "Dockerfile not found: $DOCKERFILE"

for cmd in aws docker; do
  command -v "$cmd" >/dev/null 2>&1 || die "'$cmd' not found on PATH"
done
docker buildx version >/dev/null 2>&1 || die "docker buildx is not available"

# The builder must be able to produce linux/arm64 (QEMU/binfmt via Docker Desktop, or a docker-container builder).
docker buildx inspect --bootstrap 2>/dev/null | grep "linux/arm64" >/dev/null \
  || die "current buildx builder has no linux/arm64 support. Create one: docker buildx create --name arm --driver docker-container --use --bootstrap"

# 1. Maven: JARs only
if [[ "$SKIP_MAVEN" == false ]]; then
  command -v java >/dev/null 2>&1 || die "'java' not found on PATH (JDK 17 required)"
  echo "==> Maven: building JARs in ${APP_REPO} (tests skipped)"
  (cd "$APP_REPO" && ./mvnw -B -DskipTests clean package)
fi

# 2. ECR login
echo "==> ECR login (${REGION})"
"${SCRIPT_DIR}/ecr-login.sh" --region "$REGION"

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
REGISTRY="${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com"

# 3. Build + push each service for linux/arm64
for entry in "${SERVICES[@]}"; do
  svc="${entry%%:*}"
  port="${entry##*:}"
  artifact="spring-petclinic-${svc}"
  target_dir="${APP_REPO}/${artifact}/target"

  jar="$(ls "${target_dir}/${artifact}-"*.jar 2>/dev/null | grep -v -e '-sources\.jar$' -e '-javadoc\.jar$' | head -n 1 || true)"
  [[ -n "$jar" && -f "$jar" ]] || die "JAR not found for ${svc} in ${target_dir} (run without --skip-maven)"
  artifact_name="$(basename "$jar" .jar)"

  image="${REGISTRY}/petclinic-${ENV_NAME}/${svc}:${TAG}"
  echo "==> ${svc}: linux/arm64 -> ${image}"

  docker buildx build \
    --platform linux/arm64 \
    --file "$DOCKERFILE" \
    --build-arg "ARTIFACT_NAME=${artifact_name}" \
    --build-arg "EXPOSED_PORT=${port}" \
    --tag "$image" \
    --push \
    "$target_dir"
done

echo "==> Pushed ${#SERVICES[@]} images tagged ${TAG} to ${REGISTRY}/petclinic-${ENV_NAME}/"
