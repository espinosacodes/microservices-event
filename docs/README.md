# Taller 1 - Construccion de Pipelines en Cloud

## Microservices Demo: Tacos vs Burritos

Aplicacion de votacion basada en microservicios desplegada en **Google Cloud Platform (GKE)** con pipelines de CI/CD en **GitLab CI** e infraestructura gestionada con **Terraform**.

## Arquitectura

La aplicacion consta de 3 microservicios + infraestructura:

| Servicio | Lenguaje | Puerto | Descripcion |
|----------|----------|--------|-------------|
| **vote** | Java (Spring Boot) | 8080 | Recibe votos via web UI |
| **worker** | Go | - | Consume eventos de Kafka, escribe en PostgreSQL |
| **result** | Node.js (Express) | 80 | Muestra resultados en tiempo real via WebSocket |
| **infrastructure** | - | - | PostgreSQL + Kafka (KRaft) |

## Flujo de Datos

```
Browser → Vote Service → Kafka (topic: votes) → Worker → PostgreSQL → Result Service → Browser (WebSocket)
```

## Estructura del Proyecto

```
microservices-demo/
├── .gitlab-ci.yml              # Pipeline orquestador
├── vote/                       # Servicio de votacion (Java)
│   ├── chart/                  # Helm chart + values por ambiente
│   └── .gitlab-ci.yml          # Pipeline del servicio
├── worker/                     # Procesador de votos (Go)
│   ├── chart/
│   └── .gitlab-ci.yml
├── result/                     # Visualizacion de resultados (Node.js)
│   ├── chart/
│   └── .gitlab-ci.yml
├── infrastructure/             # Helm chart: PostgreSQL + Kafka
├── terraform/                  # IaC para GKE en GCP
│   ├── modules/                # Modulos: vpc, gke, artifact-registry, iam
│   └── environments/           # tfvars por ambiente
└── docs/                       # Documentacion del proyecto
```

## Inicio Rapido

### Prerequisitos

- Google Cloud SDK (`gcloud`)
- Terraform >= 1.5
- Helm >= 3.14
- kubectl
- Docker

### 1. Configurar GCP

```bash
gcloud auth login
gcloud config set project MY_PROJECT_ID
```

### 2. Desplegar Infraestructura

```bash
cd terraform
terraform init -backend-config="bucket=MY_TF_STATE_BUCKET"
terraform plan -var-file=environments/staging/terraform.tfvars
terraform apply -var-file=environments/staging/terraform.tfvars
```

### 3. Conectar al Cluster

```bash
gcloud container clusters get-credentials microservices-demo-staging \
  --region us-central1 --project MY_PROJECT_ID
```

### 4. Desplegar Servicios

```bash
# Infraestructura (Kafka + PostgreSQL)
helm install infrastructure ./infrastructure -f infrastructure/values-staging.yaml -n staging --create-namespace

# Servicios
helm install vote ./vote/chart -f vote/chart/values-staging.yaml -n staging
helm install worker ./worker/chart -f worker/chart/values-staging.yaml -n staging
helm install result ./result/chart -f result/chart/values-staging.yaml -n staging
```

## Documentacion

- [Arquitectura](ARCHITECTURE.md)
- [Estrategia de Branching](BRANCHING_STRATEGY.md)
- [Patrones Cloud](CLOUD_PATTERNS.md)
- [Guia de Pipelines](PIPELINE_GUIDE.md)
- [Guia de Terraform](TERRAFORM_GUIDE.md)

## Variables de GitLab CI

| Variable | Descripcion |
|----------|-------------|
| `GCP_PROJECT_ID` | ID del proyecto en GCP |
| `GCP_REGION` | Region de GCP (default: us-central1) |
| `GCP_SA_KEY` | JSON key del service account de GitLab CI |
| `TF_STATE_BUCKET` | Nombre del bucket GCS para estado de Terraform |

## Metodologia

Se utiliza **Kanban** para la gestion del proyecto con tablero en GitLab Issues.
