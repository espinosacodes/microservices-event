# Guia de Pipelines CI/CD

## Estructura del Pipeline

El proyecto usa un **pipeline unificado** en `.gitlab-ci.yml` con 6 etapas:

```mermaid
graph LR
    TEST[Test] --> BUILD[Build] --> CACHE[Cache] --> DEPLOY[Deploy] --> RELEASE[Release]
    DEPLOY -.-> ROLLBACK[Rollback]

    style TEST fill:#f9f,stroke:#333
    style BUILD fill:#bbf,stroke:#333
    style CACHE fill:#ff9,stroke:#333
    style DEPLOY fill:#bfb,stroke:#333
    style RELEASE fill:#9ff,stroke:#333
    style ROLLBACK fill:#fbb,stroke:#333
```

## Etapas del Pipeline

### 1. Test Stage (solo en Merge Requests)

Ejecuta lint, tests y verificacion de builds en paralelo:

| Job | Servicio | Imagen | Que hace |
|-----|----------|--------|----------|
| `test-vote` | Java | `maven:3.9.9-eclipse-temurin-22-alpine` | `mvn compile` + `mvn test` |
| `test-result` | Node.js | `node:22-alpine` | `npm install` + `eslint` + `npm test` |
| `test-worker` | Go | `golang:1.24.1-alpine` | `go vet` + `staticcheck@v0.6.0` + `go test -race` |
| `test-docker-build` | Todos | Kaniko | Verifica que los 3 Dockerfiles compilen |

**Se ejecuta en:** Solo merge requests (`$CI_PIPELINE_SOURCE == "merge_request_event"`)

### 2. Build Stage (dev y main)

Construye imagenes Docker con **Kaniko** (sin Docker-in-Docker) y las sube al **GitLab Container Registry**:

| Job | Imagen resultante | Tag |
|-----|-------------------|-----|
| `build-vote` | `$CI_REGISTRY_IMAGE/vote:sha-XXXXXXXX` | SHA del commit |
| `build-result` | `$CI_REGISTRY_IMAGE/result:sha-XXXXXXXX` | SHA del commit |
| `build-worker` | `$CI_REGISTRY_IMAGE/worker:sha-XXXXXXXX` | SHA del commit |

**Caracteristicas:**
- Cache de layers en el registry (`--cache-repo`)
- Builds en paralelo (~25-38s cada uno)
- **Se ejecuta en:** `dev` y `main` branches

### 3. Cache Stage (pre-pull de imagenes)

El job `cache-images` actualiza el DaemonSet `image-prepuller` para forzar la descarga de las nuevas imagenes en TODOS los nodos del cluster:

```
kubectl patch daemonset image-prepuller --type='json' -p='[
  {"op": "replace", "path": "/spec/.../image", "value": "vote:sha-XXX"},
  {"op": "replace", "path": "/spec/.../image", "value": "result:sha-XXX"},
  {"op": "replace", "path": "/spec/.../image", "value": "worker:sha-XXX"}
]'
kubectl rollout status daemonset/image-prepuller --timeout=120s
```

**Resultado:** ~55-65s. Al terminar, TODOS los nodos tienen las imagenes cacheadas.

### 4. Deploy Stage

#### deploy-staging (automatico en `dev`)

1. Inyecta imagenes en `k8s/overlays/staging/kustomization.yaml` via `printf`
2. `kubectl apply -k k8s/overlays/staging`
3. Anota deployments con metadata (SHA, pipeline URL, actor)
4. Espera rollout de los 3 deployments en paralelo

**Tiempos de rollout medidos:**
| Servicio | Tiempo |
|----------|--------|
| Worker (Go) | ~1-4s |
| Result (Node.js) | ~3-6s |
| Vote (Spring Boot) | ~39-69s (JVM startup) |

#### promote-production (manual en `main`)

1. Lee el tag de staging: `kubectl get deployment vote -n staging -o jsonpath=...`
2. Re-cachea imagenes en todos los nodos (por si hay nodos nuevos)
3. Inyecta imagenes y aplica `k8s/overlays/production`
4. Espera rollout

**Nota:** No reconstruye imagenes. Usa la MISMA imagen exacta que corrio en staging.

#### deploy-status

Imprime un reporte de estado con todos los deployments en staging y production.

### 5. Release Stage

`create-release` se ejecuta despues de un deploy exitoso a produccion:
- Calcula el siguiente semver (auto-increment patch)
- Genera changelog desde commits
- Crea tag y GitLab Release via API

### 6. Rollback Stage (manual)

`rollback` acepta variables:
- `ENVIRONMENT`: `staging` o `production` (requerido)
- `REVISION`: numero de revision especifico (opcional, default: anterior)

```
kubectl rollout undo deployment/vote -n $NS
kubectl rollout undo deployment/result -n $NS
kubectl rollout undo deployment/worker -n $NS
```

**Tiempo de rollback medido:** ~2.5s (undo) + rollout time

## Pipeline de Infraestructura (Terraform)

Se ejecuta automaticamente cuando hay cambios en `terraform/**`:

```mermaid
graph LR
    VAL[Validate] --> PLAN_S[Plan<br/>Staging]
    VAL --> PLAN_P[Plan<br/>Prod]
    PLAN_S --> APPLY_S[Apply<br/>Staging<br/>manual]
    PLAN_P --> APPLY_P[Apply<br/>Prod<br/>manual]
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

| Variable | Tipo | Descripcion |
|----------|------|-------------|
| `KUBECONFIG` | File | Kubeconfig para el cluster GKE |
| `KUBE_NAMESPACE_STAGING` | Variable | `staging` |
| `KUBE_NAMESPACE_PRODUCTION` | Variable | `production` |

Las siguientes variables son **automaticas** al usar GitLab Container Registry:
- `CI_REGISTRY` — URL del registry
- `CI_REGISTRY_USER` — Usuario (gitlab-ci-token)
- `CI_REGISTRY_PASSWORD` — Token del job
- `CI_REGISTRY_IMAGE` — Base path de las imagenes

## Reglas de Ejecucion

| Evento | Test | Build | Cache | Deploy Staging | Deploy Prod |
|--------|------|-------|-------|----------------|-------------|
| MR creado/actualizado | Si | No | No | No | No |
| Push a `dev` | No | Si | Si | Si (auto) | No |
| Push a `main` | No | Si | Si | No | Si (manual) |

## Kubernetes Manifests (Kustomize)

### Estructura

```
k8s/
├── base/                          # Manifiestos base compartidos
│   ├── kustomization.yaml
│   ├── vote-deployment.yaml
│   ├── result-deployment.yaml
│   ├── worker-deployment.yaml
│   ├── vote-service.yaml
│   ├── result-service.yaml
│   ├── vote-hpa.yaml
│   ├── result-hpa.yaml
│   ├── vote-ingress.yaml
│   ├── result-ingress.yaml
│   └── prepuller-daemonset.yaml   # Image pre-caching
├── overlays/
│   ├── staging/
│   │   ├── kustomization.yaml     # ConfigMap + Secret generators
│   │   └── patches.yaml           # 1 replica, menores recursos
│   └── production/
│       ├── kustomization.yaml
│       └── patches.yaml           # Mayores recursos, hosts prod
```

### Como funciona

1. `base/` define los manifiestos sin configuracion de ambiente
2. `overlays/staging/` agrega namespace, ConfigMaps, Secrets y patches
3. En deploy time, `printf` inyecta la seccion `images:` con los tags correctos
4. `kubectl apply -k k8s/overlays/staging` aplica todo

## Depuracion

### Validar YAML localmente

```bash
# Validar syntax YAML
python3 -c "import yaml; yaml.safe_load(open('.gitlab-ci.yml')); print('OK')"

# Validar via GitLab API
curl --header "PRIVATE-TOKEN: $TOKEN" \
  --header "Content-Type: application/json" \
  --data "{\"content\": $(python3 -c 'import json; print(json.dumps(open(\".gitlab-ci.yml\").read()))')}" \
  "https://gitlab.com/api/v4/projects/PROJECT_ID/ci/lint"
```

### Verificar Kustomize output

```bash
kubectl kustomize k8s/overlays/staging
kubectl kustomize k8s/overlays/production
```

### Construir imagenes localmente

```bash
docker build -t vote:test ./vote
docker build -t worker:test ./worker
docker build -t result:test ./result
```
