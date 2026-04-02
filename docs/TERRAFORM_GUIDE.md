# Guia de Terraform

## Estructura de Modulos

```
terraform/
├── main.tf                         # Composicion de modulos
├── variables.tf                    # Variables de entrada
├── outputs.tf                      # Outputs del root module
├── providers.tf                    # Providers y versiones
├── backend.tf                      # Backend GCS para state
├── modules/
│   ├── vpc/                        # Red VPC + subnet + NAT
│   ├── gke/                        # Cluster GKE + node pool
│   ├── artifact-registry/          # Repositorio Docker
│   └── iam/                        # Service accounts + roles
└── environments/
    ├── staging/terraform.tfvars    # Variables de staging
    └── prod/terraform.tfvars       # Variables de produccion
```

## Modulos

### VPC Module (`modules/vpc/`)

Crea la red VPC con subnet, rangos secundarios para pods/services, reglas de firewall y Cloud NAT.

**Recursos creados:**
- `google_compute_network` - VPC custom
- `google_compute_subnetwork` - Subnet con secondary ranges
- `google_compute_firewall` - Allow internal traffic
- `google_compute_router` + `google_compute_router_nat` - Cloud NAT

**Inputs:**

| Variable | Tipo | Descripcion |
|----------|------|-------------|
| `project_id` | string | ID del proyecto GCP |
| `region` | string | Region GCP |
| `environment` | string | Nombre del ambiente |
| `vpc_name` | string | Nombre de la VPC |
| `subnet_cidr` | string | CIDR de la subnet |
| `pods_cidr` | string | CIDR secundario para pods |
| `services_cidr` | string | CIDR secundario para services |

**Outputs:** `network_id`, `network_name`, `subnet_id`, `pods_range_name`, `services_range_name`

### GKE Module (`modules/gke/`)

Crea el cluster GKE privado con Workload Identity y un node pool con autoscaling.

**Recursos creados:**
- `google_container_cluster` - Cluster GKE privado
- `google_container_node_pool` - Node pool con autoscaling

**Caracteristicas:**
- Private cluster (nodos sin IP publica)
- Workload Identity habilitado
- Release channel: REGULAR
- Auto-repair y auto-upgrade habilitados
- VPC-native networking

**Inputs:**

| Variable | Tipo | Descripcion |
|----------|------|-------------|
| `cluster_name` | string | Nombre del cluster |
| `network_id` | string | ID de la VPC |
| `subnet_id` | string | ID de la subnet |
| `node_machine_type` | string | Tipo de maquina para nodos |
| `min_node_count` | number | Min nodos (autoscaling) |
| `max_node_count` | number | Max nodos (autoscaling) |
| `node_sa_email` | string | Service account para nodos |

**Outputs:** `cluster_name`, `cluster_endpoint`, `cluster_ca_certificate`

### Artifact Registry Module (`modules/artifact-registry/`)

Crea un repositorio Docker en Artifact Registry con politicas de limpieza.

**Recursos creados:**
- `google_artifact_registry_repository` - Repositorio Docker

**Politicas de limpieza:**
- Mantener las 10 versiones mas recientes
- Eliminar imagenes sin tag despues de 7 dias

**Outputs:** `repository_id`, `repository_url`

### IAM Module (`modules/iam/`)

Crea service accounts con roles de minimo privilegio.

**Service accounts creados:**

| SA | Roles | Proposito |
|----|-------|-----------|
| `gke-nodes-{env}` | `logging.logWriter`, `monitoring.metricWriter`, `artifactregistry.reader` | Nodos de GKE |
| `gitlab-ci-{env}` | `container.developer`, `artifactregistry.writer`, `storage.admin` | GitLab CI/CD |

**Outputs:** `gke_node_sa_email`, `gitlab_ci_sa_email`

## Ambientes

### Staging

| Parametro | Valor |
|-----------|-------|
| Machine type | e2-medium |
| Nodos | 1 (min: 1, max: 2) |
| Subnet | 10.10.0.0/24 |
| Pods CIDR | 10.11.0.0/16 |
| Services CIDR | 10.12.0.0/20 |

### Production

| Parametro | Valor |
|-----------|-------|
| Machine type | e2-standard-2 |
| Nodos | 2 (min: 2, max: 5) |
| Subnet | 10.20.0.0/24 |
| Pods CIDR | 10.21.0.0/16 |
| Services CIDR | 10.22.0.0/20 |

## Configuracion Inicial

### 1. Crear bucket para Terraform state

```bash
# Crear bucket GCS
gsutil mb -p MY_PROJECT_ID -l us-central1 gs://my-tf-state-bucket

# Habilitar versionamiento
gsutil versioning set on gs://my-tf-state-bucket
```

### 2. Habilitar APIs necesarias

```bash
gcloud services enable \
  container.googleapis.com \
  artifactregistry.googleapis.com \
  compute.googleapis.com \
  iam.googleapis.com \
  cloudresourcemanager.googleapis.com \
  --project=MY_PROJECT_ID
```

### 3. Inicializar y desplegar staging

```bash
cd terraform

# Inicializar con backend GCS
terraform init \
  -backend-config="bucket=my-tf-state-bucket" \
  -backend-config="prefix=terraform/staging"

# Ver plan
terraform plan -var-file=environments/staging/terraform.tfvars

# Aplicar
terraform apply -var-file=environments/staging/terraform.tfvars
```

### 4. Desplegar production

```bash
# Re-inicializar para el estado de prod
terraform init \
  -backend-config="bucket=my-tf-state-bucket" \
  -backend-config="prefix=terraform/prod" \
  -reconfigure

# Ver plan
terraform plan -var-file=environments/prod/terraform.tfvars

# Aplicar
terraform apply -var-file=environments/prod/terraform.tfvars
```

## Operaciones Comunes

### Agregar un nuevo recurso

1. Crear rama: `git checkout -b infra/004-add-monitoring`
2. Editar los modulos Terraform necesarios
3. Push y crear MR hacia main
4. El pipeline ejecuta `terraform plan` automaticamente
5. Revisar el plan en el MR
6. Merge → Apply staging (manual) → Apply prod (manual)

### Destruir infraestructura

```bash
# Solo en caso de ser necesario
terraform destroy -var-file=environments/staging/terraform.tfvars
```

### Importar recursos existentes

```bash
terraform import module.vpc.google_compute_network.vpc projects/MY_PROJECT/global/networks/my-vpc
```

### Mover state entre backends

```bash
# Migrar de local a GCS
terraform init -migrate-state \
  -backend-config="bucket=my-tf-state-bucket" \
  -backend-config="prefix=terraform/staging"
```
