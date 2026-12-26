# Helm Chart Guide: petclinic-service

**Last Updated:** 2026-12-25
**Jira:** PETPLAT-107, PETPLAT-108, PETPLAT-109, PETPLAT-110, PETPLAT-111 (Epic E-16)
**Spec:** [technical-spec.md#helm-charts](technical-spec.md#helm-charts), ADR-0007

**Purpose:** Explains how the single generic chart in `helm/petclinic-service/` deploys all 8 Petclinic services to dev and prod, how values files are merged, and how to validate, change, or add a service.

## Table of Contents

1. [Chart structure](#1-chart-structure)
2. [Values hierarchy](#2-values-hierarchy)
3. [Per-service values](#3-per-service-values)
4. [Per-environment values](#4-per-environment-values)
5. [Deploy a service manually](#5-deploy-a-service-manually)
6. [Validate the chart](#6-validate-the-chart)
7. [Change resources, replicas, or environment variables](#7-change-resources-replicas-or-environment-variables)
8. [Add a new service](#8-add-a-new-service)
9. [ArgoCD integration (E-17)](#9-argocd-integration-e-17)
10. [Known gaps](#10-known-gaps)

---

## 1. Chart structure

```
helm/petclinic-service/
├── Chart.yaml                 # name petclinic-service, chart version 0.1.0
├── values.yaml                # Chart defaults (all services)
└── templates/
    ├── _helpers.tpl           # Labels, selector labels, image reference
    ├── deployment.yaml        # Probes, env, envFrom, init containers, security context
    ├── service.yaml           # ClusterIP, port = service.port
    ├── configmap.yaml         # config map + SPRING_DATASOURCE_URL when mysql.enabled
    ├── serviceaccount.yaml    # automountServiceAccountToken: false
    ├── hpa.yaml               # rendered only when autoscaling.enabled=true
    └── pdb.yaml               # rendered only when podDisruptionBudget.enabled=true
```

Each release renders the same templates. The release name is `{service}-{env}` and the namespace is `petclinic-{env}`.

## 2. Values hierarchy

Values are merged left to right. The last file wins:

```
helm/petclinic-service/values.yaml   (chart defaults)
  < helm-values/{service}.yaml       (per-service)
  < helm-values/{dev|prod}.yaml      (per-environment)
  < --set flags                      (CI image tag only)
```

Maps merge key by key. For example, `dev.yaml` sets only `resources.requests.memory`, and the CPU requests and all limits still come from the defaults or the service file.

## 3. Per-service values

One file per service in `helm-values/`:

| File | Port | Profiles | Init containers | Notes |
|------|------|----------|-----------------|-------|
| `config-server.yaml` | 8888 | docker | none | Starts first. Probes all use `/actuator/health`. |
| `discovery-server.yaml` | 8761 | docker | config-server | Eureka. |
| `api-gateway.yaml` | 8080 | docker | config-server, discovery-server | Public via ALB. CPU 200m/1000m. |
| `customers-service.yaml` | 8081 | docker,mysql | config-server, discovery-server | RDS credentials from `rds-credentials`. |
| `visits-service.yaml` | 8082 | docker,mysql | config-server, discovery-server, customers-service | RDS credentials from `rds-credentials`. |
| `vets-service.yaml` | 8083 | docker,mysql | config-server, discovery-server | RDS credentials from `rds-credentials`. |
| `genai-service.yaml` | 8084 | docker | config-server, discovery-server | `OPENAI_API_KEY` from `openai-api-key`. |
| `admin-server.yaml` | 9090 | docker | config-server, discovery-server | Component label `admin`. |

Each file sets `name`, `component`, `image.name`, `image.tag`, `service.port`, `springProfiles`, `config`, `secrets`, `initContainers`, and the replica, HPA, and PDB settings that match `k8s/overlays/prod/`.

Secrets are referenced by name and key only. No secret values appear in the repo. The Secret objects are created by External Secrets Operator from `k8s/base/external-secrets/`.

## 4. Per-environment values

| File | Replicas | HPA | PDB | Notes |
|------|----------|-----|-----|-------|
| `dev.yaml` | 1 (chart default) | off | off | Memory request 384Mi. Sets `environment: dev`, the dev ECR registry, and the dev RDS host. |
| `prod.yaml` | per service | per service | per service | Sets `environment: prod` and the prod ECR registry. Replica, HPA, and PDB values live in each service file. |

**Known gap:** `prod.yaml` has `mysql.host: RDS_ENDPOINT`. Prod renders with this placeholder and must not be synced until it is replaced with the prod RDS host from `terraform output`. See [Known gaps](#10-known-gaps).

The namespace is not in the values files. It comes from `-n petclinic-{env}` on the command line.

## 5. Deploy a service manually

Use this for one-off testing. In normal operation ArgoCD deploys (section 9).

```bash
# Example: customers-service to dev, with the image tag set by CI
helm upgrade --install customers-service-dev helm/petclinic-service/ \
  -n petclinic-dev --create-namespace \
  -f helm-values/customers-service.yaml \
  -f helm-values/dev.yaml \
  --set image.tag=<commit-sha-7>
```

Verify:

```bash
kubectl -n petclinic-dev rollout status deployment/customers-service
kubectl -n petclinic-dev get deploy,svc,hpa,pdb -l app.kubernetes.io/part-of=petclinic
```

Rollback:

```bash
helm -n petclinic-dev history customers-service-dev
helm -n petclinic-dev rollback customers-service-dev <revision>
```

Note: the release name here (`customers-service-dev`) differs from the spec example (`customers-service`). Pick one convention per cluster and use it everywhere. The ArgoCD Application names in E-17 must match whichever you choose.

## 6. Validate the chart

Run these after any change to `helm/` or `helm-values/`:

```bash
# Offline: lint and render all 16 releases (8 services x dev/prod)
bash scripts/validate-helm.sh --skip-dry-run

# Against a reachable cluster: adds kubectl apply --dry-run=client
bash scripts/validate-helm.sh

# One release
bash scripts/validate-helm.sh --service customers-service --env prod

# Keep rendered manifests for review
RENDER_DIR=/tmp/petclinic-render bash scripts/validate-helm.sh --skip-dry-run
```

Expected result: `== summary: 16 passed, 0 failed`. The prod RDS warning is expected until the placeholder is replaced.

`kubectl apply --dry-run=client` needs API discovery, so it fails when the cluster endpoint is unreachable. Use `--skip-dry-run` offline.

To render one release by hand:

```bash
helm template customers-service-prod helm/petclinic-service/ \
  -n petclinic-prod \
  -f helm-values/customers-service.yaml \
  -f helm-values/prod.yaml
```

## 7. Change resources, replicas, or environment variables

| Change | Edit | Scope |
|--------|------|-------|
| CPU/memory for one service | `helm-values/{service}.yaml` under `resources:` | One service, both envs |
| Dev-only memory | `helm-values/dev.yaml` under `resources:` | Dev only |
| Replicas or HPA for prod | `helm-values/{service}.yaml` under `replicaCount:` and `autoscaling:` | One service, prod |
| Plain env var (non-secret) | `helm-values/{service}.yaml` under `config:` | One service, both envs |
| Secret env var | `secrets:` list (name, secretName, key). Add the ExternalSecret in `k8s/base/external-secrets/` first. | One service |
| Chart-wide default | `helm/petclinic-service/values.yaml` | All services |

After any change, run `bash scripts/validate-helm.sh --skip-dry-run`. Keep `helm-values/{service}.yaml` and `k8s/overlays/prod/` in step while the overlays still exist.

## 8. Add a new service

1. Create `helm-values/{service}.yaml`. Copy an existing file of the same kind (for example `visits-service.yaml` for a MySQL service, or `genai-service.yaml` for a non-MySQL service). Set `name`, `component`, `image.name`, `service.port`, `springProfiles`, `config`, `secrets`, `initContainers`, and the replica, HPA, and PDB settings.
2. Add the service name to `ALL_SERVICES` in `scripts/validate-helm.sh`.
3. Run `bash scripts/validate-helm.sh --skip-dry-run` and confirm the new release passes.
4. Create the ArgoCD Application CRDs for dev and prod (`k8s/argocd/applications/{dev,prod}/`). This is part of E-17.
5. Add the ECR repository in Terraform (`terraform/modules/ecr`) so CI can push the image.
6. Add the service to `.github/workflows/` build and tag-update matrices.

## 9. ArgoCD integration (E-17)

ArgoCD is not installed yet. The intended setup from `docs/technical-spec.md#gitops-with-argocd`:

- One Application per service per environment (16 total). Source path `helm/petclinic-service`, with value files `helm-values/{service}.yaml` and `helm-values/{env}.yaml`.
- Dev: automated sync with prune and self-heal.
- Prod: manual sync only. Approve through the ArgoCD UI or `argocd app sync {service}-prod`.
- CI never runs `kubectl apply` or `helm upgrade`. CI commits the new image tag into `helm-values/{service}.yaml`, and ArgoCD picks it up from Git.

## 10. Known gaps

| Gap | Impact | Owner / next step |
|-----|--------|-------------------|
| `helm-values/prod.yaml` `mysql.host: RDS_ENDPOINT` | Prod customers, visits, and vets get a bad JDBC URL. Prod must not sync. | Replace with the prod RDS host from `terraform output` (host only, no port). |
| Image tags are `v1.0.0` in all values files | Not commit SHAs yet. Spec requires SHAs. | Resolved when CI (E-10) writes SHA tags. |
| `kubectl apply --dry-run=client` not run against a cluster | Schema-level check not yet done in CI or locally. | Run `scripts/validate-helm.sh` once a reachable EKS cluster exists. |
| ArgoCD Applications not created | No GitOps sync yet. | E-17. |
