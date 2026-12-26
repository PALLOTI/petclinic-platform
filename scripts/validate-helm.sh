#!/usr/bin/env bash
# Validate the generic Helm chart for every petclinic service and environment (PETPLAT-110).
#
# For each service x env (default 8 x 2 = 16 releases):
#   1. helm lint   with the service + env values files
#   2. helm template (namespace petclinic-{env}) -> rendered manifests
#   3. kubectl apply --dry-run=client on the rendered manifests
#
# Usage:
#   scripts/validate-helm.sh                      # all services, dev + prod
#   scripts/validate-helm.sh --env dev            # one environment
#   scripts/validate-helm.sh --service customers-service --env prod
#   scripts/validate-helm.sh --skip-dry-run       # lint + template only (no reachable cluster)
#
# Env overrides: HELM (default: helm), KUBECTL (default: kubectl),
#   RENDER_DIR   keep rendered manifests in this directory (default: temp dir, deleted on exit).
# Exit code: 0 if every step passes, 1 otherwise.
#
# Note: kubectl --dry-run=client still needs API discovery from the current kubeconfig context,
# so the dry-run step fails when the cluster endpoint is unreachable. Use --skip-dry-run offline.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
CHART_DIR="$REPO_ROOT/helm/petclinic-service"
VALUES_DIR="$REPO_ROOT/helm-values"

HELM="${HELM:-helm}"
KUBECTL="${KUBECTL:-kubectl}"

ALL_SERVICES=(config-server discovery-server api-gateway customers-service visits-service vets-service genai-service admin-server)
ALL_ENVS=(dev prod)

SERVICES=("${ALL_SERVICES[@]}")
ENVS=("${ALL_ENVS[@]}")
SKIP_DRY_RUN=0

usage() {
  sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env)
      [[ -n "${2:-}" ]] || { echo "error: --env needs a value (dev|prod)" >&2; exit 2; }
      ENVS=("$2"); shift 2 ;;
    --service)
      [[ -n "${2:-}" ]] || { echo "error: --service needs a value" >&2; exit 2; }
      SERVICES=("$2"); shift 2 ;;
    --skip-dry-run) SKIP_DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "error: unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

for env in "${ENVS[@]}"; do
  [[ " ${ALL_ENVS[*]} " == *" $env "* ]] || { echo "error: unknown env '$env' (dev|prod)" >&2; exit 2; }
done
for svc in "${SERVICES[@]}"; do
  [[ " ${ALL_SERVICES[*]} " == *" $svc "* ]] || { echo "error: unknown service '$svc'" >&2; exit 2; }
done

# Windows binaries (helm.exe, kubectl.exe) need Windows paths; convert when cygpath exists.
native() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi
}

WORKDIR="$(mktemp -d)"
if [[ -n "${RENDER_DIR:-}" ]]; then
  mkdir -p "$RENDER_DIR"
  OUT_DIR="$RENDER_DIR"
else
  OUT_DIR="$WORKDIR"
fi
trap 'rm -rf "$WORKDIR"' EXIT

FAILURES=0
PASSES=0
FAILED_RELEASES=()

command -v "$HELM" >/dev/null 2>&1 || { echo "error: helm not found (set HELM=/path/to/helm)" >&2; exit 2; }
command -v "$KUBECTL" >/dev/null 2>&1 || { echo "error: kubectl not found (set KUBECTL=/path/to/kubectl)" >&2; exit 2; }

CHART_NATIVE="$(native "$CHART_DIR")"

echo "== helm version: $("$HELM" version --short 2>/dev/null)"
echo "== kubectl version: $("$KUBECTL" version --client 2>/dev/null | head -1)"
echo

# Step 0: lint the chart on its own (no values). Catches template syntax errors early.
echo "-- chart lint (no values)"
if "$HELM" lint "$CHART_NATIVE" >"$WORKDIR/lint-bare.log" 2>&1; then
  echo "   PASS"
else
  echo "   FAIL"; cat "$WORKDIR/lint-bare.log"; exit 1
fi
echo

for env in "${ENVS[@]}"; do
  for svc in "${SERVICES[@]}"; do
    release="$svc-$env"
    svc_values="$(native "$VALUES_DIR/$svc.yaml")"
    env_values="$(native "$VALUES_DIR/$env.yaml")"
    out="$OUT_DIR/$release.yaml"
    ok=1

    echo "-- $release"

    # 1. lint with the real values files
    if "$HELM" lint "$CHART_NATIVE" -f "$svc_values" -f "$env_values" --namespace "petclinic-$env" >"$WORKDIR/$release.lint" 2>&1; then
      echo "   lint:     PASS"
    else
      echo "   lint:     FAIL"; sed 's/^/     /' "$WORKDIR/$release.lint"; ok=0
    fi

    # 2. render
    if "$HELM" template "petclinic-$svc" "$CHART_NATIVE" \
         --namespace "petclinic-$env" \
         -f "$svc_values" -f "$env_values" >"$out" 2>"$WORKDIR/$release.tpl.err"; then
      docs=$(grep -c '^kind:' "$out")
      echo "   template: PASS ($docs resources)"
    else
      echo "   template: FAIL"; sed 's/^/     /' "$WORKDIR/$release.tpl.err"; ok=0
    fi

    # 3. client-side dry run of the rendered output
    if [[ $SKIP_DRY_RUN -eq 1 ]]; then
      echo "   dry-run:  SKIPPED (--skip-dry-run)"
    elif [[ -s "$out" ]]; then
      if "$KUBECTL" apply --dry-run=client -f "$(native "$out")" >"$WORKDIR/$release.dry" 2>&1; then
        echo "   dry-run:  PASS"
      else
        echo "   dry-run:  FAIL"; sed 's/^/     /' "$WORKDIR/$release.dry"; ok=0
      fi
    fi

    # Known prod gap: the RDS host is a placeholder until the prod RDS endpoint is wired in.
    if [[ "$env" == "prod" ]] && grep -q 'RDS_ENDPOINT' "$out" 2>/dev/null; then
      echo "   WARN:     rendered output still contains RDS_ENDPOINT placeholder (prod mysql.host)"
    fi

    if [[ $ok -eq 1 ]]; then
      PASSES=$((PASSES + 1))
    else
      FAILURES=$((FAILURES + 1)); FAILED_RELEASES+=("$release")
    fi
    echo
  done
done

echo "== summary: $PASSES passed, $FAILURES failed"
if [[ $FAILURES -gt 0 ]]; then
  printf '   failed: %s\n' "${FAILED_RELEASES[@]}"
  exit 1
fi
exit 0
