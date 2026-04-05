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

Infraestructura: PostgreSQL + Kafka (KRaft mode)

## Flujo de Datos

```
Browser → Vote Service → Kafka (topic: votes) → Worker → PostgreSQL → Result Service → Browser (WebSocket)
```

## Estructura del Proyecto

```
microservices-demo/
├── .gitlab-ci.yml              # Pipeline unificado (test/build/cache/deploy/release/rollback)
├── vote/                       # Servicio de votacion (Java/Spring Boot)
│   └── Dockerfile              # Multi-stage: Maven → JRE Alpine
├── worker/                     # Procesador de votos (Go)
│   └── Dockerfile              # Multi-stage: Go → Alpine
├── result/                     # Visualizacion de resultados (Node.js)
│   └── Dockerfile              # Multi-stage: Node builder → Node Alpine
├── k8s/                        # Manifiestos Kubernetes (Kustomize)
│   ├── base/                   # Deployments, Services, HPAs, Ingresses
│   └── overlays/
│       ├── staging/            # ConfigMaps, Secrets, patches staging
│       └── production/         # ConfigMaps, Secrets, patches production
├── terraform/                  # IaC para GKE en GCP
│   ├── modules/                # Modulos: vpc, gke, artifact-registry, iam
│   ├── environments/           # tfvars por ambiente
│   └── .gitlab-ci.yml          # Pipeline de infraestructura
└── docs/                       # Documentacion del proyecto
```

## Pipeline CI/CD

Pipeline unificado con 6 etapas y patron **Build-Once, Deploy-Anywhere**:

| Etapa | Jobs | Cuando |
|-------|------|--------|
| **Test** | test-vote, test-result, test-worker, test-docker-build | Merge Requests |
| **Build** | build-vote, build-result, build-worker (Kaniko) | dev, main |
| **Cache** | cache-images (DaemonSet prepuller) | dev, main |
| **Deploy** | deploy-staging (auto) / promote-production (manual) | dev / main |
| **Release** | create-release (semver + changelog) | main (post-deploy) |
| **Rollback** | rollback (kubectl rollout undo) | Manual |

## Tiempos Medidos

| Metrica | Resultado |
|---------|-----------|
| Build (3 servicios en paralelo) | ~38s |
| Cache de imagenes (todos los nodos) | ~55-65s |
| Deploy Worker (Go) | **~1-4s** |
| Deploy Result (Node.js) | **~3-6s** |
| Deploy Vote (Spring Boot) | ~39-69s (JVM startup) |
| Rollback (undo commands) | **~2.5s** |
| Production deploy (update) | **~1s rollout** |

## Inicio Rapido

### Prerequisitos

- Google Cloud SDK (`gcloud`)
- Terraform >= 1.5
- kubectl
- Docker (para builds locales)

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
# Via pipeline (recomendado): push a branch dev
git push origin dev

# O manualmente:
kubectl apply -k k8s/overlays/staging -n staging
```

## Variables de GitLab CI

| Variable | Tipo | Descripcion |
|----------|------|-------------|
| `KUBECONFIG` | File | Kubeconfig para el cluster GKE |
| `KUBE_NAMESPACE_STAGING` | Variable | Namespace de staging |
| `KUBE_NAMESPACE_PRODUCTION` | Variable | Namespace de produccion |

## Documentacion

- [Arquitectura](ARCHITECTURE.md)
- [Estrategia de Branching](BRANCHING_STRATEGY.md)
- [Patrones Cloud](CLOUD_PATTERNS.md)
- [Guia de Pipelines](PIPELINE_GUIDE.md)
- [Guia de Terraform](TERRAFORM_GUIDE.md)

## Metodologia

Se utiliza **Kanban** para la gestion del proyecto con tablero en GitLab Issues.
