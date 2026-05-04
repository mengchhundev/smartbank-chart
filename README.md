# SmartBank Helm Chart

A production-ready Helm chart for deploying the SmartBank microservices platform on Kubernetes.

---

## Table of Contents

1. [Architecture Overview](#architecture-overview)
2. [Prerequisites](#prerequisites)
3. [Chart Structure](#chart-structure)
4. [Quick Start](#quick-start)
5. [Configuration Reference](#configuration-reference)
   - [Global](#global)
   - [Secrets](#secrets)
   - [Services](#services)
   - [Infrastructure](#infrastructure)
   - [Ingress](#ingress)
   - [Autoscaling & Availability](#autoscaling--availability)
6. [Environment Deployments](#environment-deployments)
   - [Local / Minikube](#local--minikube)
   - [Staging](#staging)
   - [Production](#production)
7. [Startup Order & Health Checks](#startup-order--health-checks)
8. [Accessing Services](#accessing-services)
9. [Day-2 Operations](#day-2-operations)
   - [Rolling Image Update](#rolling-image-update)
   - [Scaling a Service](#scaling-a-service)
   - [Rotating Secrets](#rotating-secrets)
   - [Expanding PVC Storage](#expanding-pvc-storage)
10. [Troubleshooting](#troubleshooting)
11. [Uninstall](#uninstall)

---

## Architecture Overview

```
Internet
   │
   ▼
[ Ingress (NGINX) ]  ← TLS terminated by cert-manager + Let's Encrypt
   │
   ▼
[ API Gateway :8080 ]  ← JWT validation · rate limiting · circuit breaking
   │
   ├──► [ Auth Service        :8081 ] ──► postgres-auth        :5432
   ├──► [ Account Service     :8082 ] ──► postgres-account     :5432
   │                                  ──► Kafka (publish)
   ├──► [ Transaction Service :8083 ] ──► postgres-transaction :5432
   │                                  ──► account-service (Feign)
   │                                  ──► Kafka (publish)
   └──► [ Notification Service:8085 ] ──► postgres-notification:5432
                                       ◄── Kafka (consume)
                                       ──► SMTP / Telegram

Platform layer:
  Discovery Server (Eureka)  :8761
  Config Server              :8888

Infrastructure:
  Redis        :6379   (API Gateway rate limiting)
  ZooKeeper    :2181   (Kafka coordination)
  Kafka        :9092   (async events)

Observability:
  Zipkin       :9411   (distributed tracing)
```

All services register with Eureka, pull config from Config Server, and push traces to Zipkin.

---

## Prerequisites

| Tool | Minimum Version | Install |
|---|---|---|
| Kubernetes cluster | 1.25+ | minikube / kind / cloud |
| Helm | 3.12+ | https://helm.sh/docs/intro/install/ |
| kubectl | matching cluster | https://kubernetes.io/docs/tasks/tools/ |
| NGINX Ingress Controller | any | `helm install ingress-nginx ingress-nginx/ingress-nginx` |
| cert-manager *(prod only)* | 1.13+ | `helm install cert-manager jetstack/cert-manager --set installCRDs=true` |

Verify your toolchain:

```bash
helm version
kubectl cluster-info
kubectl get ingressclass
```

---

## Chart Structure

```
smartbank-chart/
├── Chart.yaml                        # Chart metadata (version, appVersion)
├── values.yaml                       # Default values for all environments
├── values-prod.yaml                  # Production overrides
├── .helmignore
└── templates/
    ├── _helpers.tpl                  # Shared template helpers
    ├── NOTES.txt                     # Post-install instructions
    ├── namespace.yaml                # Namespace (when global.namespace is set)
    ├── serviceaccount.yaml           # Shared ServiceAccount
    ├── configmap.yaml                # Non-sensitive runtime config
    ├── secret.yaml                   # All credentials
    │
    ├── # ── Infrastructure ──────────────────────────
    ├── zookeeper.yaml                # ZooKeeper StatefulSet + headless Service
    ├── kafka.yaml                    # Kafka StatefulSet + headless Service
    ├── redis.yaml                    # Redis StatefulSet + Service
    ├── postgres-auth.yaml            # PostgreSQL for auth_db
    ├── postgres-account.yaml         # PostgreSQL for account_db
    ├── postgres-transaction.yaml     # PostgreSQL for transaction_db
    ├── postgres-notification.yaml    # PostgreSQL for notification_db
    │
    ├── # ── Platform Services ───────────────────────
    ├── discovery-server.yaml         # Eureka Deployment + Service
    ├── config-server.yaml            # Spring Cloud Config Deployment + Service
    │
    ├── # ── Business Services ───────────────────────
    ├── api-gateway.yaml              # Gateway Deployment + Service + HPA
    ├── auth-service.yaml             # Auth Deployment + Service + HPA + PDB
    ├── account-service.yaml          # Account Deployment + Service + HPA + PDB
    ├── transaction-service.yaml      # Transaction Deployment + Service + HPA + PDB
    ├── notification-service.yaml     # Notification Deployment + Service + PDB
    │
    ├── # ── Observability ───────────────────────────
    ├── zipkin.yaml                   # Zipkin Deployment + Service
    └── ingress.yaml                  # NGINX Ingress
```

---

## Quick Start

### 1. Add the chart locally

```bash
git clone <repo-url>
cd smart-bank-dpl
```

### 2. Create the namespace

```bash
kubectl create namespace smartbank
```

### 3. Install with development defaults

```bash
helm upgrade --install smartbank ./smartbank-chart \
  --namespace smartbank \
  --set secrets.postgresPassword=changeme \
  --set secrets.jwtSecret=$(openssl rand -base64 32) \
  --wait --timeout=10m
```

> `--wait` blocks until all Deployments and StatefulSets are ready.  
> `--timeout=10m` is recommended — JVM services take 60-120 s to start.

### 4. Verify

```bash
kubectl get pods -n smartbank
```

Expected output (all `Running/Ready`):

```
NAME                                    READY   STATUS    RESTARTS
account-service-xxxxx                   1/1     Running   0
api-gateway-xxxxx                       1/1     Running   0
auth-service-xxxxx                      1/1     Running   0
config-server-xxxxx                     1/1     Running   0
discovery-server-xxxxx                  1/1     Running   0
kafka-0                                 1/1     Running   0
notification-service-xxxxx              1/1     Running   0
postgres-account-0                      1/1     Running   0
postgres-auth-0                         1/1     Running   0
postgres-notification-0                 1/1     Running   0
postgres-transaction-0                  1/1     Running   0
redis-0                                 1/1     Running   0
transaction-service-xxxxx               1/1     Running   0
zipkin-xxxxx                            1/1     Running   0
zookeeper-0                             1/1     Running   0
```

---

## Configuration Reference

All parameters live in [values.yaml](values.yaml). Pass overrides via `-f your-values.yaml` or `--set key=value`.

### Global

| Parameter | Default | Description |
|---|---|---|
| `global.imageRegistry` | `chhundev` | Docker Hub username or full registry URL |
| `global.imageTag` | `1.0.1` | Image tag applied to all SmartBank services |
| `global.imagePullPolicy` | `IfNotPresent` | `Always` / `IfNotPresent` / `Never` |
| `global.namespace` | `""` | If set, creates a Namespace resource and pins all resources to it |
| `global.storageClass` | `""` | StorageClass for all PVCs. Empty = cluster default |

**Example — use a private registry:**

```yaml
global:
  imageRegistry: "registry.mycompany.com/smartbank"
  imageTag: "2.1.0"
  imagePullPolicy: Always
```

---

### Secrets

> **Security note:** Never commit real secret values to git.  
> Use `--set` flags at deploy time, or integrate with [Sealed Secrets](https://github.com/bitnami-labs/sealed-secrets) / [External Secrets Operator](https://external-secrets.io/).

| Parameter | Default | Description |
|---|---|---|
| `secrets.postgresUser` | `smartbank` | PostgreSQL username for all databases |
| `secrets.postgresPassword` | `smartbank123` | PostgreSQL password — **override in all environments** |
| `secrets.redisPassword` | `redis123` | Redis `requirepass` password |
| `secrets.jwtSecret` | *(base64 key)* | HS256 signing key — minimum 256 bits, base64-encoded |
| `secrets.eurekaPassword` | `eureka123` | Eureka basic-auth password |
| `secrets.configServerPassword` | `config123` | Config Server basic-auth password |
| `secrets.smtpUsername` | `apikey` | SMTP username (SendGrid API key value) |
| `secrets.smtpPassword` | `""` | SMTP password — required for email delivery |
| `secrets.telegramEnabled` | `"true"` | Enable Telegram notifications (`"true"` / `"false"`) |
| `secrets.telegramBotToken` | `""` | Telegram Bot API token |
| `secrets.telegramDefaultChatId` | `""` | Default Telegram chat/channel ID |

**Generate a secure JWT secret:**

```bash
openssl rand -base64 32
```

---

### Services

Each application service shares the same structure. Below is the pattern using `authService` as example — the same keys apply to `apiGateway`, `accountService`, `transactionService`, and `notificationService`.

| Parameter | Default | Description |
|---|---|---|
| `<service>.enabled` | `true` | Set `false` to skip deploying this service |
| `<service>.replicaCount` | `1`–`2` | Number of pod replicas |
| `<service>.image.name` | e.g. `smartbank-auth-service` | Image name (appended to `global.imageRegistry`) |
| `<service>.service.port` | varies | Container and Service port |
| `<service>.resources.requests.cpu` | `100m`–`250m` | Guaranteed CPU |
| `<service>.resources.requests.memory` | `256Mi`–`512Mi` | Guaranteed memory |
| `<service>.resources.limits.cpu` | `500m`–`1000m` | CPU ceiling |
| `<service>.resources.limits.memory` | `512Mi`–`1Gi` | Memory ceiling |
| `<service>.readinessProbe.initialDelaySeconds` | `60`–`90` | Seconds before readiness checks begin |
| `<service>.livenessProbe.initialDelaySeconds` | `90`–`120` | Seconds before liveness checks begin |

**Service ports reference:**

| Service | Port |
|---|---|
| `discoveryServer` | 8761 |
| `configServer` | 8888 |
| `apiGateway` | 8080 |
| `authService` | 8081 |
| `accountService` | 8082 |
| `transactionService` | 8083 |
| `notificationService` | 8085 |

**Additional — API Gateway JWT:**

| Parameter | Default | Description |
|---|---|---|
| `apiGateway.service.type` | `ClusterIP` | `ClusterIP` / `NodePort` / `LoadBalancer` |
| `apiGateway.jwt.accessTokenExpiration` | `900000` | Access token TTL in ms (15 min) |
| `apiGateway.jwt.refreshTokenExpiration` | `604800000` | Refresh token TTL in ms (7 days) |

**Additional — Notification Service SMTP:**

| Parameter | Default | Description |
|---|---|---|
| `notificationService.smtp.host` | `smtp.sendgrid.net` | SMTP relay hostname |
| `notificationService.smtp.port` | `587` | SMTP port (587 = STARTTLS) |

---

### Infrastructure

#### PostgreSQL

Four independent StatefulSets — one per service database.

| Parameter | Default | Description |
|---|---|---|
| `postgres.image` | `postgres:16-alpine` | PostgreSQL image |
| `postgres.resources` | see values.yaml | CPU/memory for all 4 instances |
| `postgres.auth.enabled` | `true` | Deploy auth database |
| `postgres.auth.database` | `auth_db` | Database name |
| `postgres.auth.storage` | `2Gi` | PVC size |
| `postgres.account.storage` | `2Gi` | |
| `postgres.transaction.storage` | `5Gi` | Larger — stores idempotency records |
| `postgres.notification.storage` | `2Gi` | |

#### Redis

| Parameter | Default | Description |
|---|---|---|
| `redis.enabled` | `true` | Deploy Redis |
| `redis.image` | `redis:7-alpine` | Redis image |
| `redis.service.port` | `6379` | Service port |
| `redis.storage` | `1Gi` | PVC for AOF persistence |
| `redis.resources` | see values.yaml | CPU/memory |

#### Kafka + ZooKeeper

| Parameter | Default | Description |
|---|---|---|
| `kafka.enabled` | `true` | Deploy Kafka broker |
| `kafka.image` | `bitnami/kafka:3.7` | Kafka image |
| `kafka.service.port` | `9092` | PLAINTEXT listener port |
| `kafka.storage` | `5Gi` | PVC for log segments |
| `zookeeper.enabled` | `true` | Deploy ZooKeeper |
| `zookeeper.image` | `bitnami/zookeeper:3.9` | ZooKeeper image |
| `zookeeper.service.port` | `2181` | Client port |
| `zookeeper.storage` | `1Gi` | PVC for ZooKeeper data |

> Kafka auto-creates topics `transaction.completed` and `account.notifications` on first publish.

#### Zipkin

| Parameter | Default | Description |
|---|---|---|
| `zipkin.enabled` | `true` | Deploy Zipkin tracing backend |
| `zipkin.image` | `openzipkin/zipkin:3` | Zipkin image |
| `zipkin.service.port` | `9411` | HTTP port |

---

### Ingress

| Parameter | Default | Description |
|---|---|---|
| `ingress.enabled` | `true` | Deploy Ingress resource |
| `ingress.className` | `nginx` | IngressClass name |
| `ingress.host` | `api-smartbank.next-step-go.online` | Hostname for the API |
| `ingress.tls.enabled` | `true` | Enable HTTPS |
| `ingress.tls.clusterIssuer` | `letsencrypt-prod` | cert-manager ClusterIssuer name |
| `ingress.tls.secretName` | `smartbank-tls` | TLS Secret name created by cert-manager |
| `ingress.annotations` | see values.yaml | Extra NGINX annotations |

**Disable TLS for local development:**

```yaml
ingress:
  tls:
    enabled: false
```

---

### Autoscaling & Availability

#### Horizontal Pod Autoscaler (HPA)

Disabled by default. When enabled, applies to `api-gateway`, `auth-service`, `account-service`, and `transaction-service`.

| Parameter | Default | Description |
|---|---|---|
| `hpa.enabled` | `false` | Enable HPA for business services |
| `hpa.minReplicas` | `2` | Minimum replicas |
| `hpa.maxReplicas` | `5` | Maximum replicas |
| `hpa.targetCPUUtilizationPercentage` | `70` | Scale up threshold |
| `hpa.targetMemoryUtilizationPercentage` | `80` | Scale up threshold |

#### Pod Disruption Budget (PDB)

Disabled by default. When enabled, applies to all four business services.

| Parameter | Default | Description |
|---|---|---|
| `pdb.enabled` | `false` | Enable PDB |
| `pdb.minAvailable` | `1` | Minimum pods to keep available during disruptions |

---

## Environment Deployments

### Local / Minikube

```bash
# Start minikube with NGINX ingress
minikube start --memory=6144 --cpus=4
minikube addons enable ingress

# Install (no TLS, no real secrets needed)
helm upgrade --install smartbank ./smartbank-chart \
  --namespace smartbank \
  --create-namespace \
  --set ingress.tls.enabled=false \
  --set ingress.host=smartbank.local \
  --set global.imagePullPolicy=IfNotPresent \
  --wait --timeout=12m

# Add hosts entry
echo "$(minikube ip)  smartbank.local" | sudo tee -a /etc/hosts

# Open Swagger UI
open http://smartbank.local/swagger-ui.html
```

---

### Staging

```bash
helm upgrade --install smartbank ./smartbank-chart \
  --namespace smartbank \
  --create-namespace \
  --set global.imageTag=1.0.1 \
  --set secrets.postgresPassword=$POSTGRES_PASSWORD \
  --set secrets.jwtSecret=$JWT_SECRET \
  --set secrets.redisPassword=$REDIS_PASSWORD \
  --set secrets.smtpPassword=$SMTP_PASSWORD \
  --set ingress.host=api-staging.your-domain.com \
  --wait --timeout=12m
```

---

### Production

Create a `values-secret.yaml` (gitignored — never committed):

```yaml
# values-secret.yaml  — DO NOT COMMIT
secrets:
  postgresPassword: "<strong-random-password>"
  jwtSecret: "<openssl rand -base64 32>"
  redisPassword: "<strong-random-password>"
  eurekaPassword: "<strong-random-password>"
  configServerPassword: "<strong-random-password>"
  smtpPassword: "<sendgrid-api-key>"
  telegramBotToken: "<bot-token>"
  telegramDefaultChatId: "<chat-id>"
```

```bash
helm upgrade --install smartbank ./smartbank-chart \
  --namespace smartbank \
  --create-namespace \
  -f smartbank-chart/values-prod.yaml \
  -f values-secret.yaml \
  --atomic --timeout=15m
```

> `--atomic` rolls back automatically if the release fails.

**What `values-prod.yaml` adds over defaults:**

- Business service replicas: 3 (auth, account, transaction)
- Storage sizes scaled up (50–100 Gi)
- `hpa.enabled: true` (scales 2–5 pods per service)
- `pdb.enabled: true` (1 pod always available during node maintenance)
- `config.logLevel: WARN` (less noise in production)

---

## Startup Order & Health Checks

The chart uses `initContainers` to enforce correct startup ordering. Services will not start until their dependencies pass a TCP connectivity check.

```
Phase 1 — Storage layer (no dependencies)
  ZooKeeper  ──► ready when zkServer.sh status passes
  Redis      ──► ready when redis-cli ping succeeds
  PostgreSQL (×4) ──► ready when pg_isready passes

Phase 2 — Messaging (depends on ZooKeeper)
  Kafka  ──► waits for zookeeper:2181

Phase 3 — Platform (depends on nothing except itself)
  Discovery Server  ──► Spring Boot actuator /health/readiness

Phase 4 — Config (depends on Discovery Server)
  Config Server  ──► waits for discovery-server:8761

Phase 5 — Business services (depends on their DB, Kafka, Discovery)
  Auth Service         ──► waits for postgres-auth:5432 + discovery-server
  Account Service      ──► waits for postgres-account + kafka + discovery-server
  Notification Service ──► waits for postgres-notification + kafka
  Transaction Service  ──► waits for postgres-transaction + kafka + account-service

Phase 6 — Gateway (depends on Discovery Server + Redis)
  API Gateway  ──► waits for discovery-server + redis
```

All Spring Boot services expose:
- `GET /actuator/health/readiness` — Kubernetes readiness probe
- `GET /actuator/health/liveness` — Kubernetes liveness probe
- `GET /actuator/prometheus` — Prometheus metrics scrape

---

## Accessing Services

### API / Swagger UI

```bash
# Via Ingress (if DNS/hosts is configured)
open https://api-smartbank.next-step-go.online/swagger-ui.html

# Via port-forward (any environment)
kubectl port-forward svc/api-gateway 8080:8080 -n smartbank
open http://localhost:8080/swagger-ui.html
```

### Eureka Dashboard

```bash
kubectl port-forward svc/discovery-server 8761:8761 -n smartbank
open http://localhost:8761
# Login: eureka / <secrets.eurekaPassword>
```

### Zipkin Tracing

```bash
kubectl port-forward svc/zipkin 9411:9411 -n smartbank
open http://localhost:9411
```

### Direct database access (debugging)

```bash
# Auth database
kubectl port-forward svc/postgres-auth 5432:5432 -n smartbank
psql -h localhost -U smartbank -d auth_db

# Transaction database
kubectl port-forward svc/postgres-transaction 5433:5432 -n smartbank
psql -h localhost -p 5433 -U smartbank -d transaction_db
```

### Kafka CLI (debugging)

```bash
kubectl exec -it kafka-0 -n smartbank -- \
  kafka-topics.sh --bootstrap-server localhost:9092 --list

kubectl exec -it kafka-0 -n smartbank -- \
  kafka-console-consumer.sh \
    --bootstrap-server localhost:9092 \
    --topic transaction.completed \
    --from-beginning
```

---

## Day-2 Operations

### Rolling Image Update

Update a single service without redeploying the full stack:

```bash
helm upgrade smartbank ./smartbank-chart \
  --namespace smartbank \
  --reuse-values \
  --set global.imageTag=1.0.2
```

> `--reuse-values` keeps all existing values and only applies the override.

### Scaling a Service

```bash
# Temporarily scale up transaction-service to 4 replicas
helm upgrade smartbank ./smartbank-chart \
  --namespace smartbank \
  --reuse-values \
  --set transactionService.replicaCount=4
```

### Rotating Secrets

Secrets use `helm.sh/resource-policy: keep`, so they survive `helm uninstall`. To rotate:

```bash
helm upgrade smartbank ./smartbank-chart \
  --namespace smartbank \
  --reuse-values \
  --set secrets.postgresPassword=<new-password>
```

After rotation, restart the affected services to pick up the new env value:

```bash
kubectl rollout restart deployment/auth-service -n smartbank
kubectl rollout restart deployment/account-service -n smartbank
```

### Expanding PVC Storage

PVC expansion requires the StorageClass to have `allowVolumeExpansion: true`.

```bash
# Edit the PVC directly (Helm does not manage PVC resizing)
kubectl patch pvc data-postgres-transaction-0 -n smartbank \
  -p '{"spec":{"resources":{"requests":{"storage":"20Gi"}}}}'
```

Verify:

```bash
kubectl get pvc -n smartbank
```

### Check Helm Release History

```bash
helm history smartbank -n smartbank
```

### Rollback a Release

```bash
# Roll back to the previous revision
helm rollback smartbank -n smartbank

# Roll back to a specific revision
helm rollback smartbank 3 -n smartbank
```

### Dry-run / Template Preview

Preview rendered manifests before applying:

```bash
helm template smartbank ./smartbank-chart \
  --namespace smartbank \
  -f values-prod.yaml \
  --debug
```

Validate against a live cluster (runs server-side validation):

```bash
helm upgrade smartbank ./smartbank-chart \
  --namespace smartbank \
  -f values-prod.yaml \
  --dry-run=server
```

---

## Troubleshooting

### Pods stuck in `Init` or `Pending`

```bash
# Describe the pod to see init container status
kubectl describe pod <pod-name> -n smartbank

# Watch init container logs
kubectl logs <pod-name> -n smartbank -c wait-for-postgres -f
```

Common causes:
- **PVC not bound** — StorageClass does not exist or no provisioner available. Check `kubectl get pvc -n smartbank`.
- **Init container looping** — upstream service not yet ready (normal — wait 2-3 min).
- **ImagePullBackOff** — wrong `global.imageRegistry` or `global.imageTag`. Verify the image exists: `docker pull <registry>/<name>:<tag>`.

### Spring Boot service crash-loops

```bash
kubectl logs deploy/auth-service -n smartbank --previous
```

Common causes:
- Database credentials mismatch — verify `secrets.postgresPassword` matches what was used when the DB was first initialized.
- JWT secret too short — must be at least 256-bit (32 bytes). Regenerate: `openssl rand -base64 32`.
- Config Server unreachable — check `kubectl logs deploy/config-server -n smartbank`.

### Kafka consumer not receiving messages

```bash
# Check consumer group lag
kubectl exec -it kafka-0 -n smartbank -- \
  kafka-consumer-groups.sh \
    --bootstrap-server localhost:9092 \
    --group notification-group \
    --describe
```

### Ingress returns 404 or no TLS

```bash
# Check ingress status
kubectl describe ingress smartbank-ingress -n smartbank

# Check cert-manager certificate
kubectl get certificate -n smartbank
kubectl describe certificate smartbank-tls -n smartbank

# Check ClusterIssuer
kubectl describe clusterissuer letsencrypt-prod
```

Make sure cert-manager is installed and the ClusterIssuer `letsencrypt-prod` exists before installing the chart with `ingress.tls.enabled=true`.

### Check all resource health at once

```bash
kubectl get all -n smartbank
kubectl get pvc -n smartbank
kubectl get ingress -n smartbank
kubectl get hpa -n smartbank    # if hpa.enabled=true
```

---

## Uninstall

```bash
helm uninstall smartbank -n smartbank
```

> **Note:** PersistentVolumeClaims are NOT deleted by `helm uninstall` (the Secret also has `helm.sh/resource-policy: keep`). This protects your data. To delete everything:

```bash
# Delete PVCs (IRREVERSIBLE — all database data will be lost)
kubectl delete pvc -l app.kubernetes.io/instance=smartbank -n smartbank

# Delete the secret
kubectl delete secret smartbank-secret -n smartbank

# Delete the namespace entirely
kubectl delete namespace smartbank
```
