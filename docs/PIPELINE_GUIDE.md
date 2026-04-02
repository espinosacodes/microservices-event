# Guia de Pipelines CI/CD

## Estructura de Pipelines

El proyecto usa **child pipelines** de GitLab CI. El pipeline raiz orquesta pipelines especificos por servicio.

```mermaid
graph TB
    subgraph "Root Pipeline (.gitlab-ci.yml)"
        TRIGGER[Trigger Stage]
    end

    subgraph "Service Pipelines"
        VOTE[vote/.gitlab-ci.yml]
        WORKER[worker/.gitlab-ci.yml]
        RESULT[result/.gitlab-ci.yml]
    end

    subgraph "Infrastructure Pipeline"
        TF[terraform/.gitlab-ci.yml]
    end

    TRIGGER -->|"changes: vote/**"| VOTE
    TRIGGER -->|"changes: worker/**"| WORKER
    TRIGGER -->|"changes: result/**"| RESULT
    TRIGGER -->|"changes: terraform/**"| TF
```

## Pipeline de Servicios (vote, worker, result)

Cada servicio tiene el mismo flujo de 5 etapas:

```mermaid
graph LR
    LINT[Lint] --> TEST[Test] --> BUILD[Build] --> STG[Deploy<br/>Staging] --> PROD[Deploy<br/>Production]

    style LINT fill:#f9f,stroke:#333
    style TEST fill:#f9f,stroke:#333
    style BUILD fill:#bbf,stroke:#333
    style STG fill:#bfb,stroke:#333
    style PROD fill:#fbb,stroke:#333
```

### Etapa: Lint

| Servicio | Herramienta | Imagen |
|----------|-------------|--------|
| vote (Java) | Maven Checkstyle | `maven:3.9.9-eclipse-temurin-22` |
| worker (Go) | `go vet` + `staticcheck` | `golang:1.24.1-bookworm` |
| result (Node.js) | ESLint | `node:22.12.0-slim` |

**Se ejecuta en:** MRs, develop, main

### Etapa: Test

| Servicio | Comando | Artefactos |
|----------|---------|------------|
| vote | `mvn test` | JUnit XML reports |
| worker | `go test -race -v ./...` | - |
| result | `npm test` | - |

**Se ejecuta en:** MRs, develop, main

### Etapa: Build

- Construye imagen Docker y la sube a Artifact Registry
- Tags: `${COMMIT_SHORT_SHA}` y `latest`
- Usa Docker-in-Docker (DinD)
- **Se ejecuta en:** develop, main (no en MRs)

### Etapa: Deploy Staging

- `helm upgrade --install` con `values-staging.yaml`
- Automatico al hacer merge en `develop`
- Namespace: `staging`
- Timeout: 300s

### Etapa: Deploy Production

- `helm upgrade --install` con `values-prod.yaml`
- **Manual**: requiere aprobacion explicita en GitLab
- Solo se ejecuta en `main`
- Namespace: `production`
- Timeout: 300s

## Pipeline de Infraestructura (Terraform)

```mermaid
graph LR
    VAL[Validate] --> PLAN_S[Plan<br/>Staging]
    VAL --> PLAN_P[Plan<br/>Prod]
    PLAN_S --> APPLY_S[Apply<br/>Staging]
    PLAN_P --> APPLY_P[Apply<br/>Prod]
    APPLY_S --> APPLY_P

    style VAL fill:#f9f,stroke:#333
    style PLAN_S fill:#bbf,stroke:#333
    style PLAN_P fill:#bbf,stroke:#333
    style APPLY_S fill:#fbb,stroke:#333
    style APPLY_P fill:#fbb,stroke:#333
```

### Etapas

1. **Validate**: `terraform fmt -check` + `terraform validate`
2. **Plan Staging/Prod**: Genera plan, guarda como artefacto (3 dias)
3. **Apply Staging**: Manual, aplica el plan de staging
4. **Apply Prod**: Manual, requiere que staging se haya aplicado primero

## Variables de GitLab CI

Configurar en **Settings > CI/CD > Variables**:

| Variable | Tipo | Protegida | Enmascarada | Descripcion |
|----------|------|-----------|-------------|-------------|
| `GCP_PROJECT_ID` | Variable | Si | No | ID del proyecto GCP |
| `GCP_REGION` | Variable | No | No | Region (default: us-central1) |
| `GCP_SA_KEY` | File | Si | Si | JSON key del service account |
| `TF_STATE_BUCKET` | Variable | Si | No | Bucket GCS para Terraform state |

### Como obtener el service account key

```bash
# Crear service account (si no existe via Terraform)
gcloud iam service-accounts create gitlab-ci-staging \
  --display-name="GitLab CI SA"

# Asignar roles
gcloud projects add-iam-policy-binding MY_PROJECT \
  --member="serviceAccount:gitlab-ci-staging@MY_PROJECT.iam.gserviceaccount.com" \
  --role="roles/container.developer"

gcloud projects add-iam-policy-binding MY_PROJECT \
  --member="serviceAccount:gitlab-ci-staging@MY_PROJECT.iam.gserviceaccount.com" \
  --role="roles/artifactregistry.writer"

# Generar key
gcloud iam service-accounts keys create gcp-key.json \
  --iam-account=gitlab-ci-staging@MY_PROJECT.iam.gserviceaccount.com
```

## Reglas de Ejecucion

| Evento | Lint | Test | Build | Deploy Staging | Deploy Prod |
|--------|------|------|-------|----------------|-------------|
| MR creado/actualizado | Si | Si | No | No | No |
| Push a develop | Si | Si | Si | Si (auto) | No |
| Push a main | Si | Si | Si | No | Si (manual) |

## Depuracion

### Validar YAML localmente

```bash
# Usar la herramienta de GitLab
gitlab-ci-lint .gitlab-ci.yml

# O via API
curl --header "PRIVATE-TOKEN: $TOKEN" \
  --header "Content-Type: application/json" \
  --data '{"content": "'"$(cat .gitlab-ci.yml)"'"}' \
  "https://gitlab.com/api/v4/ci/lint"
```

### Verificar Helm charts

```bash
helm template vote ./vote/chart -f vote/chart/values-staging.yaml
helm template worker ./worker/chart -f worker/chart/values-staging.yaml
helm template result ./result/chart -f result/chart/values-staging.yaml
helm template infrastructure ./infrastructure -f infrastructure/values-staging.yaml
```

### Construir imagenes localmente

```bash
docker build -t vote:test ./vote
docker build -t worker:test ./worker
docker build -t result:test ./result
```
