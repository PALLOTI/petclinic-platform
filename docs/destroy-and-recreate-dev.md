# Destroy and Recreate the Dev Environment

**Last Updated:** 2026-12-17
**Purpose:** Runbook to tear down and rebuild the dev infrastructure (`terraform/environments/dev`) with Terraform, including the blockers that must be cleared first.
**Environment:** dev only. Prod has different settings (30-day backups, final snapshot on destroy) and needs its own run-through.
**Modules:** `terraform/modules/{vpc,eks,ecr,rds}/` (the modules wired into dev)
**Jira:** PETPLAT-3, PETPLAT-4 (state backend), PETPLAT-9 (VPC), PETPLAT-15 (EKS), PETPLAT-18/19/20 (ECR), PETPLAT-24 (DB init), PETPLAT-25 (RDS)

## Table of Contents

1. [What is and is not affected](#what-is-and-is-not-affected)
2. [Known blockers](#known-blockers)
3. [Procedure: Pre-flight checks](#procedure-pre-flight-checks)
4. [Procedure: Snapshot the database (optional)](#procedure-snapshot-the-database-optional)
5. [Procedure: Remove blockers](#procedure-remove-blockers)
6. [Procedure: Destroy dev](#procedure-destroy-dev)
7. [Procedure: Post-destroy cleanup](#procedure-post-destroy-cleanup)
8. [Procedure: Recreate dev](#procedure-recreate-dev)
9. [Procedure: Restore the application layer](#procedure-restore-the-application-layer)
10. [Time estimate](#time-estimate)
11. [Related](#related)

---

## What is and is not affected

| Component | Managed by | Survives `terraform destroy`? |
|---|---|---|
| VPC, subnets, security groups, EKS cluster and nodes, ECR repos, RDS instance, KMS key, OIDC provider | `terraform/environments/dev` | **No**, destroyed and recreated |
| `petclinic/dev/rds-credentials` secret | `modules/rds` | **No**, but held for a 7-day recovery window (see [Post-destroy cleanup](#procedure-post-destroy-cleanup)) |
| S3 state bucket `petclinic-terraform-state-389010898016` and DynamoDB table `petclinic-terraform-locks` | `scripts/bootstrap-state.sh` (outside Terraform) | **Yes**. Keep them. Prod's state lives there too. |
| Application images | Maven and Docker builds from the app repo | Rebuilt from source |

---

## Known blockers

1. **ECR refuses to delete non-empty repos.** `modules/ecr` sets `force_delete = false`. `destroy` fails with `RepositoryNotEmptyException` if images exist. Empty the repos first ([Remove blockers](#procedure-remove-blockers), step 2).
2. **The DB secret stays reserved for 7 days.** `secret_recovery_window_in_days` defaults to 7. Recreating `petclinic/dev/rds-credentials` straight after destroy fails with "scheduled for deletion". Force-delete it ([Post-destroy cleanup](#procedure-post-destroy-cleanup), step 1).
3. **Cluster-created AWS resources can block VPC deletion.** Kubernetes `LoadBalancer` Services and Ingresses create ELBs and security groups outside Terraform. Remove them first ([Remove blockers](#procedure-remove-blockers), step 1).
4. **Dev takes no final DB snapshot.** `skip_final_snapshot = true`, so the data is gone once RDS is deleted. The `petclinic` schema is recreated by service auto-init, so this is acceptable for dev. Take a manual snapshot first if you need the data.
5. **Saved plan files are stale.** `dev/plan.out`, `ecr.tfplan` and `rds.tfplan` may exist in the environment directory. Never apply them. Create new plans.

---

## Procedure: Pre-flight checks

**When:** Before any destroy or recreate.
**Who:** Platform owner with Terraform apply rights on dev and AWS access to account `389010898016`.
**Time:** About 5 minutes.

**Steps:**
1. Confirm the AWS account:
   ```bash
   aws sts get-caller-identity --query Account --output text   # Must print 389010898016
   ```
2. Confirm the state bucket exists:
   ```bash
   aws s3api head-bucket --bucket petclinic-terraform-state-389010898016 && echo "state bucket OK"
   ```
3. Record the current state and outputs, outside git:
   ```bash
   cd terraform/environments/dev
   terraform state list > ../../../state-before-destroy.txt
   terraform output > ../../../outputs-before-destroy.txt
   ```
4. Note your public IP. The EKS API accepts only the IPs in `eks_public_access_cidrs`, and the value is needed again at recreate time:
   ```bash
   curl -s https://checkip.amazonaws.com
   ```

**Verify:**
- `terraform state list` returns the resources of the four dev modules.
- The two record files exist. Confirm they are not tracked: `git status --short` must not list them. If they appear, add them to `.gitignore` or move them out of the repo.

**Rollback:** Not applicable. This procedure changes nothing in AWS.

---

## Procedure: Snapshot the database (optional)

**When:** Dev data must be kept across the rebuild.
**Who:** Platform owner.
**Time:** About 10 to 20 minutes, depending on database size.

**Steps:**
1. Create the snapshot:
   ```bash
   SNAP=petclinic-dev-manual-$(date +%Y%m%d)
   aws rds create-db-snapshot \
     --db-instance-identifier petclinic-dev-mysql \
     --db-snapshot-identifier "$SNAP" \
     --region eu-central-1
   ```
2. Wait until it is available:
   ```bash
   aws rds wait db-snapshot-available --db-snapshot-identifier "$SNAP" --region eu-central-1
   ```

**Verify:**
- `aws rds describe-db-snapshots --db-snapshot-identifier "$SNAP" --region eu-central-1 --query 'DBSnapshots[0].Status' --output text` prints `available`.

**Rollback:**
- Delete the snapshot if it is no longer needed: `aws rds delete-db-snapshot --db-snapshot-identifier "$SNAP" --region eu-central-1`.
- Restoring a snapshot is **not** covered by this runbook. A restored instance sits outside Terraform and needs its own plan.

---

## Procedure: Remove blockers

**When:** Before every destroy.
**Who:** Platform owner.
**Time:** About 5 to 10 minutes.

**Steps:**
1. Remove cluster load balancers. Skip this step if nothing is deployed to the cluster yet.
   ```bash
   aws eks update-kubeconfig --name petclinic-dev --region eu-central-1
   kubectl get svc -A | grep LoadBalancer    # Delete any Service of type LoadBalancer that is found
   kubectl get ingress -A                     # Delete any Ingress that is found
   ```
   Wait a few minutes, then confirm the ELBs are gone:
   ```bash
   aws elbv2 describe-load-balancers --region eu-central-1 --query 'LoadBalancers[].LoadBalancerName' --output text
   ```
2. Empty the ECR repositories. This deletes images only. The repositories stay in place. Run in Git Bash:
   ```bash
   for repo in config-server discovery-server api-gateway customers-service \
               visits-service vets-service genai-service admin-server; do
     ids=$(aws ecr list-images --repository-name "petclinic-dev/$repo" \
           --region eu-central-1 --query 'imageIds' --output json)
     if [ "$ids" != "[]" ]; then
       aws ecr batch-delete-image --repository-name "petclinic-dev/$repo" \
         --region eu-central-1 --image-ids "$ids" >/dev/null
       echo "emptied $repo"
     fi
   done
   ```

**Verify:**
- `aws elbv2 describe-load-balancers --region eu-central-1 --query 'LoadBalancers[].LoadBalancerName' --output text` prints nothing for the petclinic cluster.
- Each ECR repo is empty: `aws ecr list-images --repository-name petclinic-dev/<service> --region eu-central-1 --query 'imageIds' --output json` prints `[]`.

**Rollback:**
- Images are rebuilt from the app repo with `./scripts/build-push-ecr.sh`, so deleted images can be restored.
- Alternative to step 2: set `force_delete = true` in `terraform/modules/ecr/main.tf` and apply it through a reviewed plan before destroying. This is a Terraform change and needs its own plan.

---

## Procedure: Destroy dev

**When:** Tearing down dev. The blockers above are cleared.
**Who:** Platform owner. Run in your own terminal. The `block-destroy.sh` hook blocks `terraform destroy` in Claude Code sessions.
**Time:** About 15 to 20 minutes. EKS and RDS are the slowest.

**Steps:**
1. Build a destroy plan and save it:
   ```bash
   cd terraform/environments/dev
   terraform plan -destroy -out destroy.plan
   ```
2. Review the plan. It must list only the dev resources from the table above and nothing in the state bucket.
3. Apply the saved plan:
   ```bash
   terraform apply destroy.plan
   ```

**Verify:**
- `terraform state list` returns nothing, or only the resources you chose to keep.

**Rollback:**
- If the destroy fails on a dependency such as a security group or ENI, wait a few minutes. Build a new plan with `terraform plan -destroy -out destroy.plan` and apply it. Do not reuse an old plan file.
- A partly destroyed environment is recovered by [Recreate dev](#procedure-recreate-dev). It applies the configuration as it is in Git.

---

## Procedure: Post-destroy cleanup

**When:** After a successful destroy, before recreate.
**Who:** Platform owner.
**Time:** About 5 minutes.

**Steps:**
1. Force-delete the DB secret so its name can be reused immediately. If you get "secret not found", the destroy already removed it.
   ```bash
   aws secretsmanager delete-secret \
     --secret-id petclinic/dev/rds-credentials \
     --force-delete-without-recovery \
     --region eu-central-1
   ```
2. Confirm nothing is left running:
   ```bash
   aws eks list-clusters --region eu-central-1 --output text
   aws rds describe-db-instances --region eu-central-1 --query 'DBInstances[].DBInstanceIdentifier' --output text
   aws ec2 describe-vpcs --region eu-central-1 --filters Name=tag:Project,Values=petclinic --query 'Vpcs[].VpcId' --output text
   aws ecr describe-repositories --region eu-central-1 --query 'repositories[].repositoryName' --output text
   ```
3. Delete stale plan files so they cannot be applied by mistake:
   ```bash
   rm -f terraform/environments/dev/plan.out terraform/environments/dev/ecr.tfplan terraform/environments/dev/rds.tfplan
   ```

**Verify:**
- No `petclinic-dev` EKS cluster and no `petclinic-dev-mysql` RDS instance are listed.
- No VPC tagged `Project=petclinic` is listed.
- No `petclinic-dev/*` ECR repositories are listed.

**Rollback:** Not applicable. The S3 state bucket and DynamoDB lock table must **never** be deleted here.

---

## Procedure: Recreate dev

**When:** After post-destroy cleanup.
**Who:** Platform owner with Terraform apply rights on dev.
**Time:** About 30 to 40 minutes. The EKS control plane and RDS take the longest.

**Steps:**
1. Update `terraform/environments/dev/terraform.tfvars` (gitignored) with your current IP and the admin principal:
   ```hcl
   eks_public_access_cidrs      = ["<your-current-ip>/32"] # curl -4 ifconfig.me
   cluster_admin_principal_arns = ["arn:aws:iam::389010898016:user/<your-user>"]
   ```
   The principal list must not be empty. The EKS module has a precondition that fails the plan if it is.
2. Initialise the backend. The bucket is not hard-coded in `backend.tf`, so pass it on the command line:
   ```bash
   cd terraform/environments/dev
   terraform init \
     -backend-config="bucket=petclinic-terraform-state-389010898016" \
     -backend-config="dynamodb_table=petclinic-terraform-locks" \
     -backend-config="region=eu-central-1"
   terraform fmt -check -recursive
   terraform validate
   ```
3. Create a new plan and review it:
   ```bash
   terraform plan -out plan.out
   ```
   Expected creates:
   - VPC, public subnets, IGW, route table and security groups
   - EKS cluster, managed node group, OIDC provider, access entries, add-ons and KMS key
   - 8 ECR repositories (`petclinic-dev/<service>`) with lifecycle policies
   - RDS instance, subnet group, `petclinic` database and the `petclinic/dev/rds-credentials` secret

   The plan must contain **no destroys**. If it does, stop and investigate.
4. Apply the saved plan:
   ```bash
   terraform apply plan.out
   ```

**Verify:**
```bash
terraform output eks_kubeconfig_command     # Run the printed command
aws eks update-kubeconfig --name petclinic-dev --region eu-central-1
kubectl get nodes                         # 2 Ready nodes (t4g.small, arm64)
kubectl get pods -n kube-system             # coredns, kube-proxy, aws-node, ebs-csi Running
aws rds describe-db-instances --db-instance-identifier petclinic-dev-mysql \
  --region eu-central-1 --query 'DBInstances[0].DBInstanceStatus' --output text   # available
```

**Rollback:**
- If the apply fails partway, build a new plan and apply it: `terraform plan -out plan.out`, then `terraform apply plan.out`.
- State is stored in S3 with versioning enabled, so earlier state versions can be recovered from the bucket if needed.

---

## Procedure: Restore the application layer

**When:** After dev infrastructure is recreated and verified.
**Who:** Platform owner with push access to ECR and deploy rights on the cluster.
**Time:** About 20 to 40 minutes.

Terraform does not manage the application. These steps are manual and must run in this order.

**Steps:**
1. Push the eight service images to the empty ECR repos. Use a commit SHA or a version tag such as `v1.0.0`. Never use `latest`:
   ```bash
   ./scripts/ecr-login.sh
   ./scripts/build-push-ecr.sh --env dev --tag v1.0.0
   ```
2. Deploy the services in this order:
   - `config-server`, then `discovery-server`
   - `customers-service` before `visits-service`, because `visits.pet_id` references `pets.id`
   - The remaining services
3. The schema is created on startup by the `mysql` profile. See `docs/database-initialization.md`. Confirm that `spring.sql.init.mode=always` is set in the config repo before relying on it.

**Verify:**
```bash
kubectl get pods -n petclinic-dev   # All services Running and Ready
```

**Rollback:**
- Redeploy the previous image tag for the failing service.
- Scale a failing service to zero with `kubectl scale deployment <service> -n petclinic-dev --replicas=0`, then investigate.

---

## Time estimate

| Phase | Time |
|---|---|
| Pre-flight and optional snapshot | 5 to 25 min |
| Remove blockers | 5 to 10 min |
| Destroy | 15 to 20 min |
| Post-destroy cleanup | 5 min |
| Recreate | 30 to 40 min |
| Restore the application layer | 20 to 40 min |

---

## Related

- Modules: `terraform/modules/{vpc,eks,ecr,rds}/`
- Docs: `docs/eks-operations.md`, `docs/ecr-operations.md`, `docs/database-initialization.md`
- Scripts: `scripts/bootstrap-state.sh`, `scripts/ecr-login.sh`, `scripts/build-push-ecr.sh`
- Spec: `docs/technical-spec.md`
