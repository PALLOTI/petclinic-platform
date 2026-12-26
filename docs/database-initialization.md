# Database Initialization Strategy

**Last Updated:** 2026-12-16
**Purpose:** Defines how the shared `petclinic` MySQL database on RDS gets its schemas for the three database-backed services (customers, vets, visits). Covers the approach, the connection string for Kubernetes ConfigMaps, and the deploy order. Implements PETPLAT-24.

## Table of Contents

1. [Approach](#approach)
2. [Database layout](#database-layout)
3. [Schema scripts](#schema-scripts)
4. [Initialization order](#initialization-order)
5. [Connection string](#connection-string)
6. [Verification](#verification)

---

## Approach

**Chosen strategy: Spring Boot auto-initialization** (not a manual or init-container job).

- Each DB-backed service runs with the `mysql` Spring profile.
- `spring.sql.init.mode=always` makes Spring run the profile's `schema.sql` (and `data.sql`) on startup.
- Each `schema.sql` starts with `CREATE DATABASE IF NOT EXISTS petclinic; USE petclinic;`, so the statement is idempotent.
- The RDS instance also creates the `petclinic` database at creation (`db_name = "petclinic"` in the rds module), so the database exists before any service starts.

**Trade-off:** Auto-init is simple for a learning project. It also means every replica runs the DDL on startup. The scripts use `CREATE TABLE IF NOT EXISTS`, so this is safe. For production schema migrations, use a migration tool such as Flyway or Liquibase instead.

**Ordering is enforced by deployment order, not by code:** deploy `customers-service` before `visits-service` (see [Initialization order](#initialization-order)).

> **Verify before relying on this:** `spring.sql.init.mode=always` must be set in the `mysql` profile config served by the config server. This was not confirmed in the app repo during PETPLAT-24. Check the config-server Git repo before the first deploy.

---

## Database Layout

One database, `petclinic`, on instance `petclinic-{env}-mysql`. All three services share it because of a cross-service foreign key: `visits.pet_id` references `pets.id`.

| Service | Tables | Foreign keys |
|---------|--------|--------------|
| customers-service | `types`, `owners`, `pets` | `pets.owner_id` → `owners.id`, `pets.type_id` → `types.id` |
| vets-service | `vets`, `specialties`, `vet_specialties` | `vet_specialties` → `vets`, `specialties` |
| visits-service | `visits` | `visits.pet_id` → `pets.id` (customers-service table) |

7 tables in total.

---

## Schema Scripts

Source files live in the application repo (`spring-petclinic-microservices`, read-only for this repo):

| Service | Schema | Data |
|---------|--------|------|
| customers-service | `spring-petclinic-customers-service/src/main/resources/db/mysql/schema.sql` | `.../db/mysql/data.sql` |
| vets-service | `spring-petclinic-vets-service/src/main/resources/db/mysql/schema.sql` | `.../db/mysql/data.sql` |
| visits-service | `spring-petclinic-visits-service/src/main/resources/db/mysql/schema.sql` | `.../db/mysql/data.sql` |

The `hsqldb/` variants are for local development only and are not used on RDS.

---

## Initialization Order

1. **customers-service**: creates `types`, `owners`, `pets`
2. **vets-service**: creates `vets`, `specialties`, `vet_specialties` (independent of step 1)
3. **visits-service**: creates `visits` (needs `pets` from step 1)

Enforce this in ArgoCD by syncing customers-service first, waiting for it to become healthy, then syncing visits-service. The vets-service can run at any point after the database exists.

---

## Connection String

Format for the Kubernetes ConfigMap (non-secret part). Credentials come from the `rds-credentials` Kubernetes Secret, synced by External Secrets Operator from `petclinic/{env}/rds-credentials`.

```
jdbc:mysql://{rds-endpoint}:3306/petclinic
```

Get the endpoint for each environment:

```bash
# dev
terraform -chdir=terraform/environments/dev output -raw rds_endpoint

# prod
terraform -chdir=terraform/environments/prod output -raw rds_endpoint
```

Example: `jdbc:mysql://petclinic-dev-mysql.abc123.eu-central-1.rds.amazonaws.com:3306/petclinic`

---

## Verification

Run these after the first deploy of each environment. Substitute `{env}` (dev or prod).

```bash
# 1. Tables exist (run from a debug pod in the cluster)
kubectl run mysql-check -n petclinic-{env} --rm -it --image=mysql:8.0 --restart=Never -- \
  mysql -h {rds-endpoint} -u petclinic -p -D petclinic -e "SHOW TABLES;"

# 2. Expected: types, owners, pets, vets, specialties, vet_specialties, visits
```

Also confirm each service's readiness probe passes (`/actuator/health/readiness`). A failing DB connection keeps readiness down.
