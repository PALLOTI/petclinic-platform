# EKS Operations: Access and Add-on Upgrades

**Last Updated:** 2026-12-15
**Purpose:** How to get kubectl access to the petclinic-{env} EKS clusters, how to grant access to more users or roles, and how to upgrade the pinned managed add-ons. Covers PETPLAT-14 and PETPLAT-84. Module: `terraform/modules/eks/`.

## Table of Contents

1. [Configure kubectl](#1-configure-kubectl)
2. [Add a user or role](#2-add-a-user-or-role)
3. [Upgrade add-on versions](#3-upgrade-add-on-versions)

---

## 1. Configure kubectl

Access is IAM-based. The principal must be listed in `cluster_admin_principal_arns` in `terraform/environments/{env}/terraform.tfvars` (gitignored).

```bash
aws eks update-kubeconfig --name petclinic-{env} --region eu-central-1
kubectl get nodes
```

The same command is exposed as a Terraform output: `terraform output eks_kubeconfig_command` (run in `terraform/environments/{env}/`).

**Verify:** `kubectl get nodes` lists 2 Ready nodes. `kubectl get pods -n kube-system` shows coredns, kube-proxy, aws-node and ebs-csi pods Running.

---

## 2. Add a user or role

Access is granted with EKS access entries, managed in Terraform.

**Procedure: Grant cluster admin to an additional principal**

**When:** A new engineer or CI role needs cluster access.
**Who:** Platform owner (Terraform apply rights on the environment).
**Time:** About 5 minutes.

**Steps:**
1. Get the principal ARN: `aws sts get-caller-identity` (run as that principal) or look it up in IAM.
2. Add the ARN to `cluster_admin_principal_arns` in `terraform/environments/{env}/terraform.tfvars`.
3. `cd terraform/environments/{env}`
4. `terraform plan -out plan.out` and confirm it shows only `aws_eks_access_entry` and `aws_eks_access_policy_association` creates.
5. `terraform apply plan.out`
6. The new principal runs `aws eks update-kubeconfig --name petclinic-{env} --region eu-central-1`.

**Verify:**
- `aws eks list-access-entries --cluster-name petclinic-{env} --region eu-central-1` includes the new ARN.
- The new principal runs `kubectl auth can-i '*' '*'` and gets `yes`.

**Rollback:**
- Remove the ARN from `cluster_admin_principal_arns`, then `terraform plan -out plan.out` and `terraform apply plan.out`.

**Notes:**
- The list must never be empty. The module has a precondition that fails the plan if it is.
- Scope is cluster-wide admin (`AmazonEKSClusterAdminPolicy`). For narrower access, change `policy_arn` in `terraform/modules/eks/main.tf` and add a per-namespace scope.

---

## 3. Upgrade add-on versions

Add-on versions are pinned in `addon_versions` (`terraform/modules/eks/variables.tf`). They are never `latest`. Upgrades are deliberate.

**Procedure: Upgrade one or more managed add-ons**

**When:** A new add-on release is needed (security fix, Kubernetes minor upgrade).
**Who:** Platform owner.
**Time:** About 15 minutes per environment.

**Steps:**
1. List compatible versions for the cluster's Kubernetes minor version. Example for coredns on 1.35:
   ```bash
   aws eks describe-addon-versions --region eu-central-1 --kubernetes-version 1.35 --addon-name coredns --query 'addons[0].addonVersions[].addonVersion' --output table
   ```
   Repeat for `kube-proxy`, `vpc-cni`, `aws-ebs-csi-driver`.
2. Set the new version in `addon_versions` in `terraform/modules/eks/variables.tf`. Do it in a branch and PR, and do dev first.
3. `cd terraform/environments/dev && terraform plan -out plan.out` and confirm only `aws_eks_addon` resources change.
4. `terraform apply plan.out`
5. Verify on dev (see below). Repeat steps 3 to 5 in `terraform/environments/prod` only after dev is healthy.

**Verify:**
- `aws eks describe-addon --cluster-name petclinic-{env} --addon-name coredns --region eu-central-1 --query addon.status` returns `"ACTIVE"`.
- `kubectl get pods -n kube-system` shows all pods Running.
- `kubectl get nodes` shows all nodes Ready.

**Rollback:**
- Set the previous version back in `addon_versions`, then plan and apply. Add-ons downgrade in place. Check the release notes before downgrading vpc-cni, since data-plane changes can be disruptive.

**Notes:**
- `resolve_conflicts_on_update` is `OVERWRITE`. Manual edits to add-on config are overwritten on the next apply.
- Upgrade the Kubernetes minor version (`cluster_version`) before the add-ons that match it. Add-on versions must match the cluster minor version.

---

## Related

- Module: `terraform/modules/eks/`
- Spec: `docs/technical-spec.md#eks-cluster`, `docs/technical-spec.md#irsa-roles`
- Jira: PETPLAT-12, PETPLAT-13, PETPLAT-14, PETPLAT-84
