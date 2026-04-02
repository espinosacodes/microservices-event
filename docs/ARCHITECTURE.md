# Arquitectura del Sistema

## Diagrama General

```mermaid
graph TB
    subgraph "Developer Workflow"
        DEV[Developer] -->|push| GL[GitLab Repository]
    end

    subgraph "GitLab CI/CD"
        GL -->|trigger| ROOT[Root Pipeline]
        ROOT -->|changes: vote/**| VOTE_CI[Vote Pipeline]
        ROOT -->|changes: worker/**| WORKER_CI[Worker Pipeline]
        ROOT -->|changes: result/**| RESULT_CI[Result Pipeline]
        ROOT -->|changes: terraform/**| TF_CI[Terraform Pipeline]

        VOTE_CI -->|lint → test → build| AR1[Artifact Registry]
        WORKER_CI -->|lint → test → build| AR2[Artifact Registry]
        RESULT_CI -->|lint → test → build| AR3[Artifact Registry]

        VOTE_CI -->|helm upgrade| GKE_DEPLOY1[Deploy to GKE]
        WORKER_CI -->|helm upgrade| GKE_DEPLOY2[Deploy to GKE]
        RESULT_CI -->|helm upgrade| GKE_DEPLOY3[Deploy to GKE]

        TF_CI -->|validate → plan → apply| GCP_INFRA[GCP Infrastructure]
    end

    subgraph "Google Cloud Platform"
        subgraph "Artifact Registry"
            AR[Docker Images]
        end

        subgraph "GKE Cluster - Staging"
            direction TB
            S_VOTE[Vote Service<br/>Java :8080]
            S_KAFKA[Kafka<br/>:9092]
            S_WORKER[Worker<br/>Go]
            S_PG[PostgreSQL<br/>:5432]
            S_RESULT[Result Service<br/>Node.js :80]

            S_VOTE -->|produce| S_KAFKA
            S_KAFKA -->|consume| S_WORKER
            S_WORKER -->|write| S_PG
            S_PG -->|read| S_RESULT
        end

        subgraph "GKE Cluster - Production"
            direction TB
            P_VOTE[Vote Service<br/>Java :8080]
            P_KAFKA[Kafka<br/>:9092]
            P_WORKER[Worker<br/>Go]
            P_PG[PostgreSQL<br/>:5432]
            P_RESULT[Result Service<br/>Node.js :80]

            P_VOTE -->|produce| P_KAFKA
            P_KAFKA -->|consume| P_WORKER
            P_WORKER -->|write| P_PG
            P_PG -->|read| P_RESULT
        end
    end

    subgraph "Users"
        BROWSER_VOTE[Browser - Vote Page]
        BROWSER_RESULT[Browser - Result Page]
    end

    BROWSER_VOTE -->|HTTP POST /vote| S_VOTE
    BROWSER_VOTE -->|HTTP POST /vote| P_VOTE
    S_RESULT -->|WebSocket| BROWSER_RESULT
    P_RESULT -->|WebSocket| BROWSER_RESULT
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

## Diagrama de Infraestructura GCP

```mermaid
graph TB
    subgraph "GCP Project"
        subgraph "VPC Network"
            subgraph "Subnet (10.x.0.0/24)"
                subgraph "GKE Cluster"
                    NP[Node Pool<br/>Autoscaling]
                    NP --> POD1[Vote Pods]
                    NP --> POD2[Worker Pods]
                    NP --> POD3[Result Pods]
                    NP --> POD4[Kafka Pod]
                    NP --> POD5[PostgreSQL Pod]
                end
            end
            NAT[Cloud NAT]
            FW[Firewall Rules]
        end

        AR[Artifact Registry<br/>Docker Repo]
        IAM[IAM<br/>Service Accounts]
        GCS[GCS Bucket<br/>Terraform State]

        IAM -->|reader| AR
        IAM -->|developer| NP
    end
```

## Decisiones de Arquitectura

### Separacion de Clusters por Ambiente

- **Staging** y **Production** en clusters GKE separados
- Aislamiento completo de recursos y red
- Diferentes configuraciones de escalado por ambiente

### Workload Identity

- Los pods de GKE se autentican con GCP usando Workload Identity
- No se necesitan service account keys dentro del cluster
- Principio de menor privilegio

### Private Cluster

- Los nodos GKE no tienen IPs publicas
- Acceso a internet via Cloud NAT
- El endpoint del master es publico (para acceso desde GitLab CI)

### Kafka en KRaft Mode

- Sin dependencia de Zookeeper
- Arquitectura simplificada
- Un solo nodo en staging, configurable para produccion
