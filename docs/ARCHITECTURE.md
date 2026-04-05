# Arquitectura del Sistema

## Diagrama General

```mermaid
graph TB
    subgraph "Developer Workflow"
        DEV[Developer] -->|push| GL[GitLab Repository]
    end

    subgraph "GitLab CI/CD — Unified Pipeline"
        GL -->|trigger| PIPE[.gitlab-ci.yml]

        subgraph "Test Stage (MR only)"
            PIPE --> T1[test-vote<br/>Maven]
            PIPE --> T2[test-result<br/>Node.js]
            PIPE --> T3[test-worker<br/>Go]
            PIPE --> T4[test-docker-build<br/>Kaniko]
        end

        subgraph "Build Stage (dev/main)"
            PIPE --> B1[build-vote<br/>Kaniko]
            PIPE --> B2[build-result<br/>Kaniko]
            PIPE --> B3[build-worker<br/>Kaniko]
            B1 -->|push| REG[GitLab Container Registry]
            B2 -->|push| REG
            B3 -->|push| REG
        end

        subgraph "Cache Stage"
            REG --> CACHE[cache-images<br/>DaemonSet Prepuller]
        end

        subgraph "Deploy Stage"
            CACHE --> STG[deploy-staging<br/>Kustomize + kubectl]
            CACHE --> PROD[promote-production<br/>Kustomize + kubectl]
        end

        subgraph "Release Stage"
            PROD --> REL[create-release<br/>GitLab Release + Semver]
        end

        subgraph "Rollback Stage"
            ROLL[rollback<br/>kubectl rollout undo]
        end

        subgraph "Infra Pipeline"
            GL -->|"changes: terraform/**"| TF[terraform/.gitlab-ci.yml<br/>validate → plan → apply]
        end
    end

    subgraph "Google Cloud Platform"
        subgraph "GKE Cluster"
            subgraph "Staging Namespace"
                S_VOTE[Vote<br/>Java :8080]
                S_KAFKA[Kafka<br/>:9092]
                S_WORKER[Worker<br/>Go]
                S_PG[PostgreSQL<br/>:5432]
                S_RESULT[Result<br/>Node.js :80]

                S_VOTE -->|produce| S_KAFKA
                S_KAFKA -->|consume| S_WORKER
                S_WORKER -->|write| S_PG
                S_PG -->|read| S_RESULT
            end

            subgraph "Production Namespace"
                P_VOTE[Vote<br/>Java :8080]
                P_KAFKA[Kafka<br/>:9092]
                P_WORKER[Worker<br/>Go]
                P_PG[PostgreSQL<br/>:5432]
                P_RESULT[Result<br/>Node.js :80]

                P_VOTE -->|produce| P_KAFKA
                P_KAFKA -->|consume| P_WORKER
                P_WORKER -->|write| P_PG
                P_PG -->|read| P_RESULT
            end

            DS[Image Prepuller DaemonSet<br/>Pre-caches images on ALL nodes]
        end
    end

    subgraph "Users"
        BROWSER_VOTE[Browser - Vote Page]
        BROWSER_RESULT[Browser - Result Page]
    end

    BROWSER_VOTE -->|HTTP POST /vote| S_VOTE
    S_RESULT -->|WebSocket| BROWSER_RESULT
```

## Diagrama de Flujo de Datos

```mermaid
sequenceDiagram
    participant B as Browser
    participant V as Vote Service (Java)
    participant K as Kafka
    participant W as Worker (Go)
    participant PG as PostgreSQL
    participant R as Result Service (Node.js)
    participant B2 as Browser (Results)

    B->>V: POST /vote {voter_id, choice}
    V->>K: Produce message to 'votes' topic
    V-->>B: 200 OK (vote registered)

    K->>W: Consume from 'votes' topic
    W->>PG: UPSERT vote (id, choice)

    loop Every 1 second
        R->>PG: SELECT vote, COUNT(*) FROM votes GROUP BY vote
        PG-->>R: Vote tallies
        R->>B2: Emit 'scores' via WebSocket
    end
```

## Diagrama del Pipeline CI/CD

```mermaid
graph LR
    subgraph "MR Pipeline"
        T[Test Stage] --> T1[test-vote]
        T --> T2[test-result]
        T --> T3[test-worker]
        T --> T4[test-docker-build]
    end

    subgraph "Dev Pipeline (→ Staging)"
        B[Build] --> B1[build-vote]
        B --> B2[build-result]
        B --> B3[build-worker]
        B1 & B2 & B3 --> C[cache-images]
        C --> D[deploy-staging<br/>AUTOMATICO]
    end

    subgraph "Main Pipeline (→ Production)"
        B4[Build] --> B5[build-vote]
        B4 --> B6[build-result]
        B4 --> B7[build-worker]
        B5 & B6 & B7 --> C2[cache-images]
        C2 --> P[promote-production<br/>MANUAL]
        P --> R[create-release]
    end
```

## Diagrama de Infraestructura GCP

```mermaid
graph TB
    subgraph "GCP Project"
        subgraph "VPC Network"
            subgraph "Subnet (10.x.0.0/24)"
                subgraph "GKE Cluster"
                    NP[Node Pool<br/>e2-medium × 3<br/>Autoscaling]
                    NP --> NS1[Namespace: staging]
                    NP --> NS2[Namespace: production]
                    NP --> NS3[Namespace: default<br/>DaemonSet prepuller]
                    NS1 --> POD1[Vote + Result + Worker Pods]
                    NS2 --> POD2[Vote + Result + Worker Pods]
                end
            end
            NAT[Cloud NAT]
            FW[Firewall Rules]
        end

        GCR[GitLab Container Registry<br/>registry.gitlab.com/...]
        IAM[IAM<br/>Service Accounts]
        GCS[GCS Bucket<br/>Terraform State]

        IAM -->|cluster-admin| NP
        GCR -->|pull images| NP
    end
```

## Kubernetes Resources por Servicio

Cada servicio se despliega con los siguientes recursos via Kustomize:

| Recurso | Vote | Result | Worker |
|---------|------|--------|--------|
| Deployment | Si | Si | Si |
| Service (ClusterIP) | :8080 | :80 | - |
| HPA | 1-5 replicas | 1-5 replicas | - |
| Ingress | vote.example.com | result.example.com | - |
| ConfigMap (shared) | app-config | app-config | app-config |
| Secret (shared) | app-secrets | app-secrets | app-secrets |

## Decisiones de Arquitectura

### Pipeline Unificado (vs Child Pipelines)

- Un solo `.gitlab-ci.yml` para todo el proyecto
- Simplifica la gestion y visibilidad de pipelines
- Build-once, deploy-anywhere: imagenes se construyen una vez con SHA del commit
- Promocion de staging a produccion sin reconstruir

### Kustomize (vs Helm)

- Manifiestos YAML puros con overlays por ambiente
- `configMapGenerator` y `secretGenerator` para inyeccion de config
- `images` transformer para override de tags en deploy time
- Mas simple y transparente que Helm templates

### Kaniko (vs Docker-in-Docker)

- No requiere Docker daemon ni modo privilegiado
- Builds mas seguros (sin acceso a Docker socket)
- Cache layer-level en el registry

### Image Pre-caching (DaemonSet)

- DaemonSet con initContainers descarga imagenes en TODOS los nodos
- `imagePullPolicy: IfNotPresent` elimina tiempos de pull durante rollout
- Resultado: deploys de Go/Node.js en ~1-6s

### Configuracion por Ambiente

- ConfigMaps para variables no sensibles (KAFKA_HOST, DATABASE_HOST)
- Secrets para credenciales (DATABASE_PASSWORD)
- Generados por Kustomize con hash suffix para rollout automatico al cambiar

### Workload Identity

- Los pods de GKE se autentican con GCP usando Workload Identity
- No se necesitan service account keys dentro del cluster
- Principio de menor privilegio
