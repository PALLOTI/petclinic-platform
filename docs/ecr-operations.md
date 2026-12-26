# ECR Operations: Build, Push, and Login

**Last Updated:** 2026-12-15
**Purpose:** Commands to log Docker in to the petclinic ECR registry and to build and push the 8 service images as ARM64 for the Graviton EKS nodes. Covers the initial manual push (PETPLAT-85); CI handles later builds.
**Jira:** PETPLAT-18, PETPLAT-19, PETPLAT-20, PETPLAT-21, PETPLAT-85
**Spec:** [ECR Container Registry](./technical-spec.md#ecr-container-registry), [Docker Build](./technical-spec.md#docker-build)

## Table of Contents

1. [Prerequisites](#prerequisites)
2. [Log in to ECR](#log-in-to-ecr)
3. [Build JARs and push images (initial, dev)](#build-jars-and-push-images-initial-dev)
4. [Verify](#verify)
5. [Troubleshooting](#troubleshooting)

---

## Prerequisites

| Requirement | Check |
|-------------|-------|
| AWS CLI authenticated to account `389010898016` | `aws sts get-caller-identity` |
| ECR repositories exist (`terraform apply` on `environments/dev`) | `aws ecr describe-repositories --region eu-central-1 --repository-names petclinic-dev/config-server` |
| Docker Desktop running with buildx | `docker buildx version` |
| buildx builder with `linux/arm64` | `docker buildx inspect --bootstrap \| grep linux/arm64` |
| JDK 17 on `PATH` | `java -version` |
| App repo cloned next to this repo | `../spring-petclinic-microservices` (or `--app-repo`) |

If no arm64 builder is listed, create one:

```bash
docker buildx create --name arm --driver docker-container --use --bootstrap
```

---

## Log in to ECR

```bash
./scripts/ecr-login.sh                    # eu-central-1 (default)
./scripts/ecr-login.sh --region eu-central-1
```

The script runs:

```bash
aws ecr get-login-password --region eu-central-1 | docker login --username AWS --password-stdin 389010898016.dkr.ecr.eu-central-1.amazonaws.com
```

---

## Build JARs and push images (initial, dev)

Maven builds the JARs only. The `buildDocker` Maven profile is not used. `docker buildx` builds each image for `linux/arm64` and pushes it to `petclinic-dev/<service>:v1.0.0`.

```bash
./scripts/build-push-ecr.sh --env dev --tag v1.0.0
```

Re-use JARs from a previous Maven build:

```bash
./scripts/build-push-ecr.sh --env dev --tag v1.0.0 --skip-maven
```

Equivalent manual commands for one service (`customers-service`, port 8081):

```bash
cd ../spring-petclinic-microservices
./mvnw -B -DskipTests clean package

REGISTRY=389010898016.dkr.ecr.eu-central-1.amazonaws.com
JAR=$(ls spring-petclinic-customers-service/target/spring-petclinic-customers-service-*.jar | grep -v -e sources -e javadoc | head -n1)

docker buildx build \
  --platform linux/arm64 \
  --file docker/Dockerfile \
  --build-arg ARTIFACT_NAME="$(basename "$JAR" .jar)" \
  --build-arg EXPOSED_PORT=8081 \
  --tag "$REGISTRY/petclinic-dev/customers-service:v1.0.0" \
  --push \
  spring-petclinic-customers-service/target
```

Service ports come from the spec Service Inventory, not from the pom.xml `docker.image.exposed.port` value (which is wrong for several services).

| Service | EXPOSED_PORT |
|---------|--------------|
| config-server | 8888 |
| discovery-server | 8761 |
| api-gateway | 8080 |
| customers-service | 8081 |
| visits-service | 8082 |
| vets-service | 8083 |
| genai-service | 8084 |
| admin-server | 9090 |

---

## Verify

List the tags in ECR:

```bash
aws ecr describe-images --region eu-central-1 --repository-name petclinic-dev/customers-service --query 'imageDetails[].imageTags'
```

Confirm the image is arm64:

```bash
docker buildx imagetools inspect 389010898016.dkr.ecr.eu-central-1.amazonaws.com/petclinic-dev/customers-service:v1.0.0 | grep -i "Platform"
```

Expected: `linux/arm64`.

---

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| `current buildx builder has no linux/arm64 support` | Create a `docker-container` builder (see Prerequisites). |
| `JAR not found for <service>` | Run without `--skip-maven`, or check the Maven build output. |
| `no basic auth credentials` on push | Re-run `./scripts/ecr-login.sh`. ECR tokens expire after 12 hours. |
| `repository does not exist` on push | Run `terraform apply` for `environments/dev` (PETPLAT-20). |
| Tag rejected in prod | Prod repositories are IMMUTABLE. Use a new tag; do not overwrite. |
