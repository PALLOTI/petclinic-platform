# Environment overlays (E-9)

Kustomize overlays over `k8s/base/`. Source of truth: [docs/technical-spec.md#kubernetes-overlays](../../docs/technical-spec.md#kubernetes-overlays).

| Overlay | Command | Sync |
|---------|---------|------|
| `dev` | `kubectl apply -k k8s/overlays/dev` | ArgoCD auto-sync (once E-14 is live) |
| `prod` | `kubectl apply -k k8s/overlays/prod` | ArgoCD manual sync |

These settings are the requirements for `helm-values/dev.yaml` and `helm-values/prod.yaml` (E-16). When the Helm values files exist, they replace these overlays; this directory then goes away.

## Dev (PETPLAT-45)

| Setting | Value |
|---------|-------|
| Namespace | `petclinic-dev` |
| Replicas | 1 per service (base default) |
| HPA | none |
| PDB | none |
| Resource limits | base values (512Mi memory limit per service) |
| Image repo | `petclinic-dev/<service>` |
| Image tag | commit SHA, set by CI. `IMAGE_TAG` placeholder until the initial deploy (PETPLAT-85) |

## Prod (PETPLAT-46, PETPLAT-47)

| Service | Replicas | HPA min / max | CPU target |
|---------|----------|---------------|------------|
| config-server | 2 | none | none |
| discovery-server | 2 | none | none |
| api-gateway | 2 | 2 / 6 | 70% |
| customers-service | 2 | 2 / 4 | 70% |
| visits-service | 2 | 2 / 4 | 70% |
| vets-service | 2 | 2 / 4 | 70% |
| genai-service | 1 | 1 / 3 | 70% |
| admin-server | 1 | none | none |

- Namespace `petclinic-prod`, image repo `petclinic-prod/<service>`, image tag SHA or release tag.
- HPAs are in `prod/hpa.yaml` (autoscaling/v2). They need Metrics Server on EKS (PETPLAT-72); without it, the HPAs show `<unknown>` targets and do not scale.
- Resource limits are unchanged from base. The spec gives no prod-specific numbers, so this is a gap to close with the Helm values.
- PodDisruptionBudgets in `prod/pdb.yaml`: minAvailable 1 for config-server, discovery-server, api-gateway, customers, visits and vets (spec: prod only). No E-9 story covers them, so they were added from the spec.

## Placeholders in base

| Placeholder | Replaced by |
|-------------|-------------|
| `ACCOUNT_ID` | AWS account ID, via the overlay `images:` entries (or CI) |
| `IMAGE_TAG` | Commit SHA, written by CI |
| `RDS_ENDPOINT` (customers, visits, vets ConfigMaps) | RDS endpoint host from `terraform output`, without port |

Do not apply `k8s/base/` directly. It has no namespace, so the resources would land in `default`. Always apply through an overlay.
