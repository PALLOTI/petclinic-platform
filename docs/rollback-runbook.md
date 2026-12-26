# Rollback Runbook — Petclinic Services

**Last Updated:** 2026-12-26
**Jira:** PETPLAT-54 (rollback strategy), PETPLAT-87 (image tag update mechanism)

**Purpose:** Roll back a petclinic service to its previous image after a bad deployment, using GitOps (Git revert of the image tag) as the primary path and ArgoCD / kubectl as fallbacks.

## Table of Contents

1. [Background](#background)
2. [Decision Guide](#decision-guide)
3. [Procedure: GitOps rollback (primary)](#procedure-gitops-rollback-primary)
4. [Procedure: Single-service GitOps rollback](#procedure-single-service-gitops-rollback)
5. [Procedure: ArgoCD rollback (prod)](#procedure-argocd-rollback-prod)
6. [Procedure: ArgoCD rollback (dev, auto-sync disabled)](#procedure-argocd-rollback-dev-auto-sync-disabled)
7. [Procedure: Emergency kubectl rollout undo](#procedure-emergency-kubectl-rollout-undo)
8. [Pre-checks: confirm the old image still exists](#pre-checks-confirm-the-old-image-still-exists)
9. [Known Limitations](#known-limitations)

---

## Background

Image tags flow through Git, not through `kubectl`:

1. The application repo's build workflow pushes `petclinic-{env}/{service}:<sha7>` to ECR and fires `repository_dispatch` (`app-image-built`).
2. `.github/workflows/update-image-tags.yml` in this repo sets `image.tag` in `helm-values/{service}.yaml` and commits it as `ci: update image tags to <sha> (<services>)`.
3. ArgoCD reconciles the Application `{service}-{env}`:
   - **dev:** automated sync with prune and self-heal. Git is the source of truth; manual cluster edits are reverted.
   - **prod:** manual sync. A new commit shows as OutOfSync until someone syncs.

Because of this, the rollback target is always a previous commit in `helm-values/`.

| Environment | Sync mode | Rollback path |
|-------------|-----------|---------------|
| dev | Automated (prune, self-heal) | GitOps revert. ArgoCD rollback requires auto-sync disabled first. |
| prod | Manual | GitOps revert + `argocd app sync`, or ArgoCD rollback to a history ID |

ArgoCD refuses `argocd app rollback` on any app with automated sync enabled ([ArgoCD docs: rollback cannot be performed against an application with automated sync enabled](https://argo-cd.readthedocs.io/en/stable/user-guide/auto_sync/)).

---

## Decision Guide

| Situation | Use |
|-----------|-----|
| Any environment, default choice | [GitOps rollback](#procedure-gitops-rollback-primary) |
| Only one of several services in a bad commit is broken | [Single-service GitOps rollback](#procedure-single-service-gitops-rollback) |
| Prod, Git change must be undone immediately and the sync is already applied | [ArgoCD rollback (prod)](#procedure-argocd-rollback-prod) |
| Dev, need ArgoCD history rollback | [ArgoCD rollback (dev)](#procedure-argocd-rollback-dev-auto-sync-disabled) |
| Cluster is down or ArgoCD is unavailable | [Emergency kubectl rollout undo](#procedure-emergency-kubectl-rollout-undo) (break-glass; dev self-heal will revert it unless auto-sync is off) |

Replace `{env}` with `dev` or `prod`, `{service}` with one of the 8 service names (`config-server`, `discovery-server`, `api-gateway`, `customers-service`, `visits-service`, `vets-service`, `genai-service`, `admin-server`).

---

## Procedure: GitOps rollback (primary)

**When:** A deployed image for `{service}` in `{env}` is faulty and the previous image is known good.
**Who:** Anyone with push access to the platform repo (`main`) and ArgoCD sync rights for `{env}`.
**Time:** About 5 minutes in dev (auto-sync picks up within the reconciliation interval, up to about 3 minutes); about 5 minutes plus sync in prod.

**Steps:**
1. Find the commit that set the bad tag:
   ```bash
   cd petclinic-platform
   git fetch origin main
   git log --oneline -n 10 -- helm-values/{service}.yaml
   ```
2. Confirm the previous tag (the one to restore):
   ```bash
   git show <bad-commit-sha>^:helm-values/{service}.yaml | grep -A1 '^image:'
   ```
3. Revert the commit. This undoes every service changed in that commit. If other services in the commit are healthy, use [Single-service GitOps rollback](#procedure-single-service-gitops-rollback) instead.
   ```bash
   git revert --no-edit <bad-commit-sha>
   git push origin HEAD:main
   ```
4. Dev only: wait for auto-sync, or force a refresh:
   ```bash
   argocd app get {service}-dev --refresh
   ```
5. Prod only: sync manually after confirming the diff:
   ```bash
   argocd app diff {service}-prod
   argocd app sync {service}-prod
   ```

**Verify:**
- The application is Synced and Healthy:
  ```bash
  argocd app get {service}-{env}
  ```
- The running image matches the restored tag. Use the `image.tag` value from step 2:
  ```bash
  kubectl get deploy {service} -n petclinic-{env} -o jsonpath='{.spec.template.spec.containers[0].image}'
  ```
- Rollout completes:
  ```bash
  kubectl rollout status deploy/{service} -n petclinic-{env} --timeout=300s
  ```

**Rollback:**
- The revert is itself a commit. To re-apply the bad version, revert the revert commit: `git revert --no-edit <revert-commit-sha>` and push.

---

## Procedure: Single-service GitOps rollback

**When:** A commit updated several services, and only `{service}` must return to its previous tag.
**Who:** Same as GitOps rollback.
**Time:** About 5 minutes plus sync.

**Steps:**
1. Identify the last good commit for this service (the commit before the bad one):
   ```bash
   git log --oneline -n 10 -- helm-values/{service}.yaml
   ```
2. Restore only that file from the good commit:
   ```bash
   git checkout <good-commit-sha> -- helm-values/{service}.yaml
   git commit -m "rollback: {service} image tag to <previous-sha>"
   git push origin HEAD:main
   ```
3. Sync as in [GitOps rollback](#procedure-gitops-rollback-primary) step 4 or 5.

**Verify:** Same checks as [GitOps rollback](#procedure-gitops-rollback-primary). Confirm `git show HEAD -- helm-values/` touches only `{service}.yaml`.

**Rollback:**
- `git revert --no-edit HEAD` and push, then sync.

---

## Procedure: ArgoCD rollback (prod)

**When:** Prod `{service}-prod` has been synced to a bad revision and a fast revert to the previous history entry is needed. Git must be corrected afterwards (see step 4).
**Who:** Prod sync rights in ArgoCD (team lead approval recommended).
**Time:** About 5 minutes.

**Steps:**
1. List the history and pick the ID of the last good deployment:
   ```bash
   argocd app history {service}-prod
   ```
2. Roll back. Omitting the ID rolls back to the immediately previous deployment:
   ```bash
   argocd app rollback {service}-prod <history-id>
   ```
3. Confirm the rollback is healthy (see Verify below).
4. Fix Git so the next sync does not re-deploy the bad tag. Follow [GitOps rollback](#procedure-gitops-rollback-primary) steps 1–3 (revert the bad commit) and push. Do not sync the revert until the cluster is confirmed stable.

**Verify:**
```bash
argocd app get {service}-prod
kubectl rollout status deploy/{service} -n petclinic-prod --timeout=300s
```
The app should show `Synced` to the rolled-back revision, and the rollout should be complete. ArgoCD will show OutOfSync against Git until step 4 is pushed; that is expected.

**Rollback:**
- Roll forward: `argocd app sync {service}-prod` to the current Git HEAD after the fix is pushed.

---

## Procedure: ArgoCD rollback (dev, auto-sync disabled)

**When:** Dev `{service}-dev` needs an ArgoCD history rollback. Automated sync must be disabled first, because ArgoCD refuses rollback while auto-sync is on.
**Who:** Anyone with ArgoCD sync rights for dev.
**Time:** About 10 minutes.

**Steps:**
1. Disable automated sync:
   ```bash
   argocd app set {service}-dev --sync-policy none
   ```
2. Find the target history ID and roll back:
   ```bash
   argocd app history {service}-dev
   argocd app rollback {service}-dev <history-id>
   ```
3. Fix Git with [GitOps rollback](#procedure-gitops-rollback-primary) steps 1–3.
4. Re-enable automated sync once Git and the cluster match:
   ```bash
   argocd app set {service}-dev --sync-policy automated --auto-prune --self-heal
   ```

**Verify:**
```bash
argocd app get {service}-dev
kubectl rollout status deploy/{service} -n petclinic-dev --timeout=300s
```

**Rollback:**
- Re-enable automated sync (step 4) and sync to Git HEAD. Do not leave dev with auto-sync off; it stops picking up new builds.

---

## Procedure: Emergency kubectl rollout undo

**When:** ArgoCD and Git are unavailable, or the bad release must be stopped in seconds. Break-glass only. Document the incident afterwards.
**Who:** Cluster admin on-call.
**Time:** About 2 minutes.

**Steps:**
1. For dev, disable self-heal first, or ArgoCD reverts the change within seconds:
   ```bash
   argocd app set {service}-dev --sync-policy none
   ```
   If ArgoCD is unreachable, skip this step and expect the undo to be reverted once ArgoCD is back.
2. Undo the rollout:
   ```bash
   kubectl rollout undo deploy/{service} -n petclinic-{env}
   ```
3. Record the state and then fix Git with [GitOps rollback](#procedure-gitops-rollback-primary). Git must match the cluster before automated sync is re-enabled.

**Verify:**
```bash
kubectl rollout status deploy/{service} -n petclinic-{env} --timeout=300s
kubectl get deploy {service} -n petclinic-{env} -o jsonpath='{.spec.template.spec.containers[0].image}'
```

**Rollback:**
- `kubectl rollout undo` is itself a rollout. Undo it again with `kubectl rollout undo --to-revision=<n>` (see `kubectl rollout history deploy/{service} -n petclinic-{env}`).

---

## Pre-checks: confirm the old image still exists

A rollback fails with `ImagePullBackOff` if the target image has been expired by the ECR lifecycle policy. Check before rolling back:

```bash
aws ecr describe-images \
  --region eu-central-1 \
  --repository-name petclinic-{env}/{service} \
  --image-ids imageTag=<previous-sha7>
```

- Dev repositories are MUTABLE and prod repositories are IMMUTABLE (see the ECR module). A prod tag cannot be overwritten, so the image for a given SHA is stable.
- If the image is missing, rebuild the previous commit through the build workflow in the application repo instead of re-pointing the tag.

---

## Known Limitations

- **The procedures in this runbook have not been exercised end to end.** PETPLAT-54 requires a test of: deploy a bad image → `git revert` → ArgoCD sync → service recovered. Record the result here once done.
- Deployment names are assumed to equal the service name (`deploy/{service}`). Verify with `kubectl get deploy -n petclinic-{env}` before relying on the kubectl commands.
- Rollback does not reverse database schema changes. Services that use RDS (customers, visits, vets) must have backward-compatible schema changes.
- `kubectl rollout undo` bypasses GitOps and creates drift until Git is fixed.
