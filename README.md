# UrbanBank OpsWatch

UrbanBank OpsWatch is a full-stack banking operations monitoring platform. It demonstrates application monitoring, incident simulation, JWT authentication, Kubernetes self-healing, containerization, CI with GitHub Actions, and observability with Prometheus and Grafana.

## Architecture

```text
Users
  |
  v
React + TypeScript frontend served by Nginx
  |
  | REST API and Server-Sent Events
  v
FastAPI backend
  |              |                    |
  v              v                    v
PostgreSQL   Prometheus metrics   Kubernetes API
  |              |
  v              v
Persistent    Grafana dashboards
storage       and alerts

GitHub ---> GitHub Actions ---> validation and build reports
```

### Main components

- **Frontend:** React, TypeScript, Vite, and Nginx.
- **Backend:** FastAPI, SQLAlchemy async, PostgreSQL, APScheduler, PyJWT, and the Kubernetes Python client.
- **Database:** PostgreSQL stores branches, metrics, alerts, and incidents.
- **Authentication:** Backend-issued JWT tokens with server-side role authorization.
- **Monitoring:** Prometheus collects backend and PostgreSQL exporter metrics. Grafana visualizes them.
- **CI:** GitHub Actions runs the workflow defined in [.github/workflows/ci.yml](./.github/workflows/ci.yml).
- **Orchestration:** Kubernetes manages replicas, services, health probes, autoscaling, storage, and recovery.

The source architecture diagram is available in [docs/ARCHITECTURE.md](./docs/ARCHITECTURE.md).

## Full System Architecture Mermaid Code

The following diagram shows the user path, API path, persistence, authentication, Kubernetes control path, CI/CD path, and observability path.

```mermaid
flowchart TB
    user[User / Operator Browser]
    github[GitHub Repository<br/>main branch]
    actions[GitHub Actions]
    registry[Container Registry<br/>future CD target]

    subgraph edge[Application Edge]
        ingress[Kubernetes Ingress / NodePort]
        frontend[Frontend Pod<br/>React + TypeScript + Nginx]
    end

    subgraph app[Application Layer]
        api[Backend Pods<br/>FastAPI + Uvicorn<br/>2-10 replicas via HPA]
        auth[JWT Authentication<br/>login, signature, expiry, roles]
        scheduler[APScheduler<br/>metric collection and branch auto-healing]
        kubeclient[Kubernetes Python Client]
    end

    subgraph data[Data Layer]
        postgres[(PostgreSQL)]
        pgpvc[(PostgreSQL PVC)]
        dbexporter[PostgreSQL Exporter]
    end

    subgraph platform[Kubernetes Platform]
        deployment[Backend Deployment]
        service[Backend ClusterIP Service]
        hpa[Horizontal Pod Autoscaler]
        probes[Startup / Readiness / Liveness Probes]
        rbac[Backend ServiceAccount + RBAC]
        secrets[Kubernetes Secret]
        config[ConfigMap]
    end

    subgraph observability[Observability]
        prometheus[Prometheus]
        promstorage[(Prometheus PVC)]
        grafana[Grafana]
        grafstorage[(Grafana PVC)]
        alerts[Grafana Alerts / Operator Notifications]
    end

    user -->|HTTPS / HTTP| ingress
    ingress --> frontend
    frontend -->|POST /auth/login| auth
    frontend -->|REST + Bearer JWT| api
    frontend -->|SSE /dashboard/stream| api
    auth --> api
    api -->|read/write branches, metrics,<br/>alerts, incidents| postgres
    postgres --> pgpvc
    api -->|background jobs| scheduler
    scheduler --> postgres
    api -->|/metrics| prometheus
    postgres --> dbexporter
    dbexporter --> prometheus
    prometheus --> promstorage
    prometheus --> grafana
    grafana --> grafstorage
    grafana --> alerts

    api -->|pod list/delete for admin recovery| kubeclient
    kubeclient --> rbac
    rbac --> deployment
    deployment --> service
    deployment --> probes
    hpa -->|CPU/memory scaling| deployment
    config --> api
    secrets --> api

    github -->|push, pull request, or manual run| actions
    actions -->|checkout, verify, build| github
    actions -->|build images in future CD| registry
    registry -->|pull immutable image tags| deployment
```

### Request and control-plane boundaries

- **User/data plane:** browser, frontend, backend, database, and monitoring APIs.
- **Kubernetes control plane:** Deployments, Services, probes, HPA, RBAC, ConfigMaps, Secrets, and PersistentVolumeClaims.
- **CI control plane:** GitHub, GitHub Actions, image build, artifact archive, and future registry deployment.
- **Observability plane:** backend metrics, PostgreSQL exporter, Prometheus, Grafana, and alerts.

## Complete API Reference

The backend runs at `http://localhost:8000` in Docker Compose. In Kubernetes, access it through the backend Service or the configured Ingress.

### Root and health endpoints

| Method | Endpoint | Authentication | Purpose |
|---|---|---|---|
| `GET` | `/` | None | Returns application identity and status. |
| `GET` | `/health` | None | Liveness/readiness health response used by Kubernetes probes. |
| `GET` | `/metrics` | None | Prometheus metrics endpoint exposed by instrumentation. |
| `GET` | `/dashboard/stream` | Browser session | Server-Sent Events stream for connected and metric-update events. |

### Authentication endpoints

| Method | Endpoint | Authentication | Purpose |
|---|---|---|---|
| `POST` | `/auth/login` | None | Verifies credentials and returns a signed JWT. |

Example:

```bash
curl -X POST http://localhost:8000/auth/login \
  -H 'Content-Type: application/json' \
  -d '{"email":"admin@urbanbank.com","password":"<configured-password>"}'
```

The response contains:

```json
{
  "access_token": "<jwt>",
  "token_type": "bearer",
  "expires_in": 1800,
  "user": {
    "email": "admin@urbanbank.com",
    "name": "UrbanBank Platform Admin",
    "role": "platform_admin"
  }
}
```

The frontend sends the token on protected requests:

```text
Authorization: Bearer <access_token>
```

### Branch and incident endpoints

| Method | Endpoint | Authentication | Purpose |
|---|---|---|---|
| `GET` | `/branches` | Read access | Lists branches with latest metrics and status. |
| `GET` | `/branches/{branch_id}` | Read access | Gets one branch snapshot. |
| `POST` | `/simulate/incident/{branch_id}` | Platform Admin or Operations Analyst | Creates a database-backed critical incident. |
| `POST` | `/simulate/heal/{branch_id}` | Platform Admin or Operations Analyst | Heals the simulated branch incident. |

Simulation workflow:

```mermaid
sequenceDiagram
    actor operator as Operator
    participant ui as React Dashboard
    participant api as FastAPI
    participant db as PostgreSQL
    participant scheduler as APScheduler

    operator->>ui: Click Simulate Failure
    ui->>api: POST /simulate/incident/{branch_id}<br/>Authorization: Bearer JWT
    api->>api: Verify signature, expiry, and operator role
    api->>db: Create critical metric, alert, and incident
    db-->>api: Commit transaction
    api-->>ui: SimulationResponse
    scheduler->>db: Periodically find critical branches
    scheduler->>db: Resolve recovered branch and incident
    ui->>api: GET branch/dashboard data
    api-->>ui: Healthy or critical state
```

### Metrics and dashboard endpoints

| Method | Endpoint | Authentication | Purpose |
|---|---|---|---|
| `GET` | `/metrics/{branch_id}` | Read access | Returns the latest metric for a branch. |
| `GET` | `/metrics/{branch_id}/history` | Read access | Returns up to 60 readings in chart order. |
| `GET` | `/dashboard/summary` | Read access | Returns branch count, active alerts, incidents today, and average uptime. |
| `GET` | `/dashboard/bank-ops-kpis` | Read access | Returns transaction success, latency, error rate, network uptime, replication lag, and alert volumes. |

### Alert endpoints

| Method | Endpoint | Authentication | Purpose |
|---|---|---|---|
| `GET` | `/alerts` | Read access | Lists alerts, optionally filtered by `branch_id` and `limit`. |
| `GET` | `/alerts/active` | Read access | Lists unresolved alerts, optionally filtered by branch. |
| `PATCH` | `/alerts/{alert_id}/resolve` | Platform Admin or Operations Analyst | Resolves an alert and records the resolution timestamp. |
| `POST` | `/alerts/webhooks/grafana` | Grafana integration | Accepts and logs Grafana alert webhook payloads. |

### Incident history endpoints

| Method | Endpoint | Authentication | Purpose |
|---|---|---|---|
| `GET` | `/incidents?page=1&page_size=50` | Read access | Returns paginated incidents, optionally filtered by branch. |
| `GET` | `/incidents/{branch_id}` | Read access | Returns incidents for one branch. |

### Kubernetes administration endpoint

| Method | Endpoint | Authentication | Purpose |
|---|---|---|---|
| `POST` | `/admin/kubernetes/fail-backend-pod` | Platform Admin only | Deletes one running backend pod so the Deployment recreates it. |

Kubernetes recovery workflow:

```mermaid
sequenceDiagram
    actor admin as Platform Admin
    participant ui as React Dashboard
    participant api as FastAPI Backend
    participant k8s as Kubernetes API
    participant deployment as Backend Deployment
    participant service as Backend Service

    admin->>ui: Click Fail backend pod
    ui->>api: POST /admin/kubernetes/fail-backend-pod<br/>Bearer JWT
    api->>api: Require platform_admin claim
    api->>k8s: List running pods with app=backend
    api->>k8s: Delete selected pod
    k8s-->>api: Deletion accepted
    api-->>ui: PodFailureResponse
    deployment->>k8s: Detect replicas below desired count
    k8s->>deployment: Create replacement pod
    deployment->>service: Add replacement after readiness passes
    service-->>ui: Continue routing traffic to healthy pods
```

### API error behavior

- `401 Unauthorized`: missing, invalid, or expired JWT.
- `403 Forbidden`: valid JWT but insufficient role.
- `404 Not Found`: requested branch, alert, or resource does not exist.
- `409 Conflict`: no running backend pod is available for the recovery test.
- `502 Bad Gateway`: Kubernetes API rejects the pod operation.
- `503 Service Unavailable`: backend cannot access Kubernetes control.

## End-to-End Runtime Workflows

### Login and dashboard workflow

```mermaid
sequenceDiagram
    actor user as User
    participant browser as Browser
    participant frontend as Frontend
    participant backend as FastAPI
    participant db as PostgreSQL
    participant stream as SSE Broker

    user->>browser: Enter email and password
    browser->>backend: POST /auth/login
    backend->>backend: Verify password and create JWT
    backend-->>browser: access_token and user role
    browser->>frontend: Store session metadata and token
    frontend->>backend: GET /branches with Bearer JWT
    frontend->>backend: GET /dashboard/summary
    frontend->>backend: GET /dashboard/bank-ops-kpis
    backend->>db: Query operational data
    db-->>backend: Branches, metrics, alerts, incidents
    backend-->>frontend: Dashboard responses
    frontend->>backend: GET /dashboard/stream
    backend->>stream: Register subscriber
    stream-->>frontend: connected and metrics_updated events
```

### CI and deployment workflow

```mermaid
sequenceDiagram
    actor developer as Developer
    participant git as GitHub
    participant actions as GitHub Actions
    participant docker as Docker
    participant registry as Container Registry
    participant k8s as Kubernetes
    participant smoke as Smoke Tests

    developer->>git: Push commit to main
    git->>actions: Push, pull request, or manual run
    actions->>git: Checkout repository
    actions->>actions: Install backend dependencies
    actions->>actions: Compile and import FastAPI
    actions->>actions: Run frontend tests and build
    actions-->>git: Build result and uploaded artifacts
    developer->>docker: Build backend and frontend images
    docker->>registry: Push immutable commit-tagged images
    registry->>k8s: Kubernetes pulls image tags
    k8s->>k8s: Apply manifests and perform rolling update
    k8s->>smoke: Expose updated services
    smoke-->>k8s: Health and authenticated API results
```

## DevOps and CI/CD Pipeline Workflow

The following workflow shows how source code moves from a developer change through GitHub Actions validation and into the runtime platforms.

```mermaid
flowchart LR
    developer[Developer] -->|git push| github[GitHub main branch]
    github -->|checkout| actions[GitHub Actions]

    subgraph ci[Continuous Integration]
        actions --> snapshot[Project snapshot]
        snapshot --> backendDeps[Create Python venv<br/>Install backend dependencies]
        backendDeps --> backendVerify[Compile and import FastAPI]
        backendVerify --> frontendDeps[Install frontend dependencies]
        frontendDeps --> frontendBuild[Build React/Vite bundle]
        frontendBuild --> quality[Lint and package reports]
        quality --> artifacts[Archive reports and dist artifacts]
    end

    artifacts --> dockerBuild[Build Docker images]
    dockerBuild --> local[Docker Compose local runtime]
    dockerBuild --> registry[Container registry]
    registry --> deploy[Kubernetes deployment]

    subgraph runtime[Kubernetes runtime]
        deploy --> config[ConfigMaps and Secrets]
        deploy --> workloads[Deployments and Pods]
        workloads --> services[Services and Ingress]
        services --> users[Users and operators]
        workloads --> probes[Readiness and liveness probes]
        probes --> healing[Deployment self-healing and HPA]
    end

    workloads --> metrics[Backend and exporter metrics]
    metrics --> prometheus[Prometheus]
    prometheus --> grafana[Grafana dashboards and alerts]
    grafana --> operators[Operations team]
```

### CI workflow implemented in GitHub Actions

1. A developer commits and pushes code to the GitHub `main` branch.
2. GitHub Actions checks out the repository.
3. GitHub Actions records the commit, tool versions, and project snapshot.
4. GitHub Actions creates a clean Python virtual environment.
5. Backend dependencies are installed from [Backend/requirements.txt](./Backend/requirements.txt).
6. Python files are compiled and the FastAPI application is imported.
7. Frontend dependencies are installed with `npm install`.
8. Frontend tests and the React/Vite production bundle are run.
9. Lint output, build summaries, and frontend artifacts are uploaded as workflow artifacts.
10. The build is marked successful only when the required verification stages pass.

The CI-only `JWT_SECRET_KEY` configured in [.github/workflows/ci.yml](./.github/workflows/ci.yml) allows the backend to import during validation. It is not a production credential.

### Continuous delivery deployment flow

The current GitHub Actions workflow is focused on CI validation. Kubernetes deployment is currently performed separately:

```bash
docker build -t urbanbank-backend:latest ./Backend
docker build -t urbanbank-frontend:latest ./Frontend
minikube image load urbanbank-backend:latest
minikube image load urbanbank-frontend:latest
kubectl apply -k k8s/
kubectl rollout status deployment/backend -n urbanbank
kubectl rollout status deployment/frontend -n urbanbank
```

For a complete automated CD pipeline, the next stages would be:

1. Build backend and frontend images.
2. Tag images with the immutable Git commit SHA.
3. Push images to a private container registry.
4. Update Kubernetes deployments to use those image tags.
5. Apply the manifests with `kubectl` or a deployment tool.
6. Wait for rollout completion.
7. Run authenticated API and health smoke tests.
8. Automatically stop the release if the rollout or smoke tests fail.

### Runtime operations flow

- **Traffic:** users access the frontend through a Kubernetes Service or Ingress.
- **API calls:** the frontend sends REST requests with a JWT Bearer token.
- **Application data:** the backend reads and writes PostgreSQL data.
- **Recovery:** Kubernetes replaces failed backend pods and the HPA adjusts replica count.
- **Monitoring:** Prometheus scrapes backend and PostgreSQL exporter metrics.
- **Alerting:** Grafana presents dashboards and alerts to operators.
- **Auditability:** GitHub Actions records the commit, build stages, result, and uploaded artifacts.

## Docker

Docker Compose is the local multi-container environment defined in [docker-compose.yml](./docker-compose.yml).

### Compose services

| Service | Purpose | Port |
|---|---|---:|
| `db` | PostgreSQL database | `5432` |
| `backend` | FastAPI API | `8000` |
| `frontend` | Nginx-served React application | `8081` |
| `prometheus` | Time-series metrics collection | `9090` |
| `grafana` | Dashboards and alerting | `3001` |
| `postgres-exporter` | PostgreSQL metrics for Prometheus | `9187` |

Important Docker behavior:

- Containers communicate through Compose DNS. The backend connects to PostgreSQL using `db`, not `localhost`.
- PostgreSQL uses a named volume so data survives container recreation.
- The database has a health check, and the backend waits for the database to become healthy.
- Backend and frontend containers use restart policies.
- The frontend uses a multi-stage build: Node builds the application and Nginx serves the compiled files.

Run the local stack:

```bash
docker compose up --build -d
docker compose ps
```

Useful URLs:

- Frontend: <http://localhost:8081>
- Backend: <http://localhost:8000>
- Prometheus: <http://localhost:9090>
- Grafana: <http://localhost:3001>

## Kubernetes

Kubernetes manifests are in [k8s/](./k8s/) and are assembled with [k8s/kustomization.yaml](./k8s/kustomization.yaml).

### Kubernetes resources

- **Namespace:** `urbanbank`
- **Deployments:** backend, frontend, PostgreSQL, Prometheus, Grafana, and PostgreSQL exporter.
- **Services:** stable networking for backend, frontend, monitoring, and database workloads.
- **ConfigMap:** non-sensitive application configuration.
- **Secret:** database and authentication configuration. Replace development values before production.
- **PersistentVolumeClaims:** PostgreSQL, Prometheus, and Grafana storage.
- **HPA:** scales backend replicas based on CPU and memory.
- **PDB:** helps preserve availability during voluntary disruptions.
- **RBAC:** gives the backend only the Kubernetes permissions required for the pod-recovery demonstration.
- **Probes:** startup, readiness, and liveness checks protect traffic and restart unhealthy containers.

Deploy:

```bash
kubectl apply -k k8s/
kubectl get pods -n urbanbank
kubectl get services -n urbanbank
kubectl rollout status deployment/backend -n urbanbank
```

### Pod recovery flow

The Platform Admin dashboard operation performs a real Kubernetes pod deletion:

1. The frontend sends a Bearer JWT to the backend.
2. The backend verifies the token and requires the `platform_admin` role.
3. The backend uses its restricted Kubernetes ServiceAccount to delete one backend pod.
4. The Deployment detects that the desired replica count is not met.
5. Kubernetes creates a replacement pod.
6. Readiness checks pass and the Service routes traffic to the replacement.

A pod is ephemeral; it is not a permanent server. The Deployment maintains the desired pods and the Service provides stable networking.

### Application healing versus Kubernetes healing

- **Application healing:** the scheduler detects simulated critical branches and updates branch state, alerts, and incidents in PostgreSQL.
- **Kubernetes healing:** the Deployment recreates failed or deleted backend pods.

These are separate recovery layers for separate failure domains.

## GitHub Actions

GitHub Actions runs the workflow in [.github/workflows/ci.yml](./.github/workflows/ci.yml) on pushes, pull requests, and manual workflow dispatches.

Pipeline stages:

1. **Checkout:** fetches the GitHub repository and selected ref.
2. **Project Snapshot:** records tool versions, commit, and source counts.
3. **Backend Dependencies:** creates a clean Python virtual environment and installs requirements.
4. **Backend Verify:** compiles Python files and imports the FastAPI application.
5. **Frontend Dependencies:** installs frontend packages with npm.
6. **Frontend Tests:** runs the Vitest suite.
7. **Frontend Build:** creates the Vite production bundle.
8. **Quality Notes:** records frontend lint output.
9. **Package Report:** uploads build reports and frontend distribution files as workflow artifacts.

The pipeline uses a CI-only JWT secret so backend imports can be validated. This is not a production secret.

GitHub Actions is currently a CI pipeline. Kubernetes deployment is performed separately with the Kubernetes manifests. A full CD extension would build images, tag them with the commit SHA, push them to a registry, deploy them with `kubectl`, wait for rollout completion, and run smoke tests.

## Authentication and authorization

Login is handled by the backend at `POST /auth/login`.

```text
Email/password
    |
    v
Backend verification
    |
    v
Signed JWT with email, role, and expiration
    |
    v
Frontend sends Authorization: Bearer <token>
```

Roles:

- **Platform Admin:** operational actions and Kubernetes pod recovery.
- **Operations Analyst:** incident simulation, healing, and alert resolution.
- **Auditor:** read-only access.

The frontend permission checks control the user experience, but the backend is the security boundary. Protected backend endpoints independently validate the JWT and role.

Configure these values through deployment secrets:

```text
JWT_SECRET_KEY
JWT_EXPIRE_MINUTES
ADMIN_PASSWORD
OPS_PASSWORD
AUDITOR_PASSWORD
```

Do not use the development values in [k8s/secret.yaml](./k8s/secret.yaml) in production. Use a secret manager or create Kubernetes Secrets during deployment.

## Observability

```text
FastAPI /metrics ------> Prometheus ------> Grafana
PostgreSQL exporter ---> Prometheus ------> Grafana
```

Prometheus collects:

- Backend health and application metrics.
- Branch status metrics.
- Incident counters and active incident gauges.
- PostgreSQL exporter metrics.
- Kubernetes-discovered targets.

Grafana provides dashboards and alerting for operators.

## Testing and verification

Frontend tests and build:

```bash
cd Frontend
npm test -- --run
npm run build
```

Backend compilation:

```bash
python -m compileall Backend
```

Configuration validation:

```bash
docker compose config -q
kubectl kustomize k8s/
```

## Interview summary

> I separated the system into application, container, orchestration, CI, and observability layers. React is served by Nginx, FastAPI exposes APIs and Prometheus metrics, and PostgreSQL stores operational data. Docker Compose provides a reproducible local environment with health checks and persistent volumes. Kubernetes manages replicated services, stable networking, probes, autoscaling, storage, ConfigMaps, Secrets, PodDisruptionBudgets, and RBAC. GitHub Actions provides pipeline-as-code for dependency installation, backend verification, frontend tests, builds, and artifact uploads. Prometheus and Grafana provide monitoring and alerting. JWT authentication is issued and verified by the backend, and role authorization is enforced server-side. Application healing and Kubernetes pod healing are separate because they address different failure domains.

## Repository links

- [Backend](./Backend/)
- [Frontend](./Frontend/)
- [Kubernetes manifests](./k8s/)
- [Prometheus configuration](./prometheus/prometheus.yml)
- [Grafana provisioning](./grafana/)
- [.github/workflows/ci.yml](./.github/workflows/ci.yml)
- [Project report](./PROJECT_REPORT.md)
