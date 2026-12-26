# Secrets Operations (External Secrets Operator)

Operational runbook for application secrets: how they are created in AWS Secrets Manager,
how External Secrets Operator (ESO) syncs them into Kubernetes, and how to add a new one.

Spec: [Secrets Management](./technical-spec.md#secrets-management), [IRSA Roles](./technical-spec.md#irsa-roles),
[Terraform Modules](./technical-spec.md#terraform-modules). Stories: PETPLAT-33 to PETPLAT-37.

## Components

| Piece | Where | Owner |
|-------|-------|-------|
| RDS credentials `petclinic/{env}/rds-credentials` | `terraform/modules/rds` | Terraform (PETPLAT-23) |
| OpenAI key `petclinic/{env}/openai-api-key` | `terraform/modules/secrets` | Terraform (PETPLAT-33) |
| Optional Config Server Git credentials | `terraform/modules/secrets` (flag `create_config_server_git_secrets`) | Terraform (PETPLAT-33) |
| ESO IRSA role `petclinic-{env}-eso-role` | `terraform/modules/eks` | Terraform (PETPLAT-37) |
| ESO controller, `external-secrets` namespace | `scripts/install-external-secrets.sh` | Operator, kubectl |
| ServiceAccount `external-secrets-sa` (IRSA annotation) | `k8s/base/external-secrets/external-secrets-sa.yaml` | Operator, kubectl |
| ClusterSecretStore `aws-secrets-manager` | `k8s/base/external-secrets/cluster-secret-store.yaml` | Operator, kubectl |
| ExternalSecret CRs | `k8s/base/external-secrets/*.yaml` | Operator, kubectl (per namespace) |

Secrets are encrypted with the default `aws/secretsmanager` KMS key. ESO reads them with
IRSA only (`secretsmanager:GetSecretValue`, `secretsmanager:DescribeSecret` on `petclinic/*`).

## Supplying secret values

Values are never written to Git or to YAML. Terraform takes them as sensitive variables:

```bash
# Option A: terraform/environments/{env}/terraform.tfvars (gitignored)
openai_api_key = "sk-..."

# Option B: environment variable, nothing written to disk
export TF_VAR_openai_api_key="sk-..."
```

Then plan and apply as usual (`terraform plan -out plan.out`, then `terraform apply plan.out`).
Note: the value is stored in the Terraform state (S3, encrypted, versioned). Restrict access to the state bucket.

## First-time install of ESO (per cluster)

```bash
# 1. Point kubectl at the cluster
aws eks update-kubeconfig --name petclinic-dev --region eu-central-1

# 2. Install the operator, the IRSA-annotated ServiceAccount and the ClusterSecretStore.
#    The role ARN comes from `terraform output eso_role_arn` in the env directory.
./scripts/install-external-secrets.sh --env dev

# 3. Check
kubectl get pods -n external-secrets
kubectl get clustersecretstore aws-secrets-manager   # STATUS should be Valid / Ready
```

The pinned ESO version is set at the top of the script (`ESO_VERSION`, `ESO_CHART_VERSION`).
Upgrade both together and re-run the script.

## Applying the ExternalSecrets for an environment

The ExternalSecret manifests are templates. Render them with `envsubst` before applying:

```bash
export NAMESPACE=petclinic-dev   # or petclinic-prod
export ENVIRONMENT=dev           # or prod

envsubst '${NAMESPACE} ${ENVIRONMENT}' < k8s/base/external-secrets/rds-credentials.yaml | kubectl apply -f -
envsubst '${NAMESPACE} ${ENVIRONMENT}' < k8s/base/external-secrets/openai-api-key.yaml  | kubectl apply -f -
```

Verify (the K8s Secret appears after the first sync, usually within seconds):

```bash
kubectl get externalsecret -n "$NAMESPACE"          # STATUS: SecretSynced, READY: True
kubectl get secret rds-credentials openai-api-key -n "$NAMESPACE"
kubectl get secret openai-api-key -n "$NAMESPACE" -o jsonpath='{.data.OPENAI_API_KEY}' | base64 -d | wc -c   # do not print the value
```

Refresh interval is 1h. To force an immediate sync after rotating a value:

```bash
kubectl annotate externalsecret openai-api-key -n "$NAMESPACE" force-sync="$(date +%s)" --overwrite
```

## Adding a new secret

1. **Terraform.** In `terraform/modules/secrets/`, add a sensitive variable for the value and an
   `aws_secretsmanager_secret` plus `aws_secretsmanager_secret_version` pair named
   `${var.project}/${var.environment}/<name>`. Expose its ARN as an output. Wire the variable through
   both `terraform/environments/{dev,prod}/` (`variables.tf`, `main.tf`, `outputs.tf`).
   Run `terraform fmt -recursive`, `terraform validate` in both environments, then plan and apply.
2. **Scope check.** If the secret is not under the `petclinic/` prefix, the ESO policy
   (`terraform/modules/eks/main.tf`, `eso_read`) does not cover it and must be widened deliberately.
3. **ExternalSecret.** Add `k8s/base/external-secrets/<name>.yaml` modelled on `openai-api-key.yaml`,
   with `secretKey` (the K8s key), `remoteRef.key` = `petclinic/${ENVIRONMENT}/<name>`. For a JSON
   secret, add `remoteRef.property`.
4. **Consume.** Reference the K8s Secret from the Deployment (`env[].valueFrom.secretKeyRef`).
5. **Validate.** `kubectl apply --dry-run=client --validate=false -f <rendered file>`, then apply and check
   `kubectl get externalsecret` shows `SecretSynced`.

## Troubleshooting

| Symptom | Check |
|---------|-------|
| ExternalSecret `SecretSyncedError`, AccessDenied | ESO role trust and policy. `kubectl describe clustersecretstore aws-secrets-manager`. Confirm the `external-secrets-sa` annotation matches `terraform output eso_role_arn`. |
| ClusterSecretStore not Valid | ServiceAccount missing in `external-secrets`, or wrong `region`. |
| `no matches for kind "ExternalSecret"` | CRDs not installed. Re-run `install-external-secrets.sh`. |
| Secret exists but value is stale | Force-sync (see above). Check the secret version in Secrets Manager. |
