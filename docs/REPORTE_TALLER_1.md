# Taller 1: Construccion de Pipelines en Cloud

**Materia:** Ingenieria de Software V
**Estudiantes:** Santiago Espinosa, Juan Esteban Gomez
**Fecha:** 13 de abril de 2026
**Repositorio:** https://gitlab.com/espinosacodes/microservices-event

---

## Tabla de Contenido

1. [Introduccion](#1-introduccion)
2. [Estrategias de Branching](#2-estrategias-de-branching)
3. [Patrones de Diseno Cloud](#3-patrones-de-diseno-cloud)
4. [Diagrama de Arquitectura](#4-diagrama-de-arquitectura)
5. [Pipeline de Desarrollo](#5-pipeline-de-desarrollo)
6. [Pipeline de Infraestructura](#6-pipeline-de-infraestructura)
7. [Implementacion de Infraestructura](#7-implementacion-de-infraestructura)
8. [Demostracion en Vivo](#8-demostracion-en-vivo)
9. [Documentacion](#9-documentacion)
10. [Conclusiones](#10-conclusiones)

---

## 1. Introduccion

Este proyecto implementa un pipeline CI/CD completo para una aplicacion de votacion basada en microservicios ("Tacos vs Burritos") desplegada en Google Kubernetes Engine (GKE). La aplicacion consta de 3 microservicios:

| Servicio | Lenguaje | Puerto | Rol |
|----------|----------|--------|-----|
| **Vote** | Java / Spring Boot | 8080 | Recibe votos via HTTP POST, publica a Kafka |
| **Worker** | Go / Sarama | - | Consume eventos de Kafka, escribe en PostgreSQL |
| **Result** | Node.js / Express | 80 | Lee de PostgreSQL, emite resultados via WebSocket |

La infraestructura incluye Kafka como broker de mensajes y PostgreSQL como base de datos, ambos desplegados dentro del cluster de Kubernetes. El pipeline de CI/CD esta implementado en GitLab CI con un enfoque de **build-once, deploy-anywhere**: las imagenes se construyen una sola vez con un tag inmutable (SHA del commit) y se promueven entre ambientes sin reconstruir.

---

## 2. Estrategias de Branching

Se implementan dos estrategias de branching complementarias, una para cada equipo:

### 2.1 Equipo de Desarrollo: Simplified GitFlow

Se utiliza **Kanban** como metodologia agil con tablero en GitLab Issues. El flujo de branches es:

| Rama | Proposito | Protegida | Despliega a |
|------|-----------|-----------|-------------|
| `main` | Codigo en produccion | Si | Production (manual) |
| `dev` | Integracion de features | Si | Staging (automatico) |
| `feature/<id>-<desc>` | Nuevas funcionalidades | No | Solo tests en MR |
| `bugfix/<id>-<desc>` | Correccion de bugs | No | Solo tests en MR |
| `hotfix/<id>-<desc>` | Fixes de emergencia | No | Production (urgente) |

**Flujo de trabajo:**
1. Developer crea `feature/*` desde `dev`
2. Abre Merge Request hacia `dev` — el pipeline ejecuta tests automaticamente
3. Al mergear a `dev`, el pipeline construye imagenes y despliega a staging automaticamente
4. Para produccion, se crea MR de `dev` a `main` — deploy manual requiere aprobacion

**Justificacion:** Simplified GitFlow da a los desarrolladores ramas aisladas para trabajar, mientras mantiene `dev` como branch de integracion y `main` como branch estable de produccion.

### 2.2 Equipo de Operaciones: Trunk-Based Development

| Rama | Proposito | Protegida |
|------|-----------|-----------|
| `main` | Fuente de verdad de infraestructura | Si |
| `infra/<id>-<desc>` | Cambios de infraestructura | No |

**Flujo de trabajo:**
1. Crear `infra/*` desde `main`
2. `terraform plan` se ejecuta automaticamente en el MR
3. Al mergear, `terraform apply` requiere aprobacion manual
4. Orden: staging primero, luego produccion

**Justificacion:** Los cambios de infraestructura no tienen concepto de "staging branch" en Terraform. Los planes son efimeros (3 dias), y la aprobacion manual en cada apply protege contra errores.

---

## 3. Patrones de Diseno Cloud

Se implementan 5 patrones de diseno cloud nativos:

### 3.1 CQRS (Command Query Responsibility Segregation)

**Definicion:** Separa las operaciones de escritura (commands) de las de lectura (queries) en modelos independientes.

**Implementacion:**
- **Command side:** Browser → Vote Service (HTTP POST) → Kafka → Worker → PostgreSQL (INSERT/UPDATE)
- **Query side:** PostgreSQL → Result Service (SELECT cada 1s) → Browser (WebSocket)

**Beneficio:** Cada lado escala independientemente con HPAs separados para Vote y Result.

### 3.2 Event Sourcing

**Definicion:** Almacena el estado como una secuencia de eventos inmutables en vez de solo el estado actual.

**Implementacion:**
- Cada voto es un evento inmutable en el topic `votes` de Kafka
- Kafka mantiene el log completo: `{voter1, vote: a}`, `{voter1, vote: b}` (cambio de voto)
- Worker materializa la vista actual en PostgreSQL con UPSERT:
  ```sql
  INSERT INTO votes (id, vote) VALUES ($1, $2)
  ON CONFLICT (id) DO UPDATE SET vote = $2
  ```
- Si PostgreSQL se pierde, se puede reconstruir re-procesando los eventos de Kafka

**Beneficio:** Auditoria completa, replay de eventos, y reconstruccion de estado.

### 3.3 Pub/Sub (Publisher/Subscriber)

**Definicion:** Desacopla productores de consumidores usando un broker intermediario.

**Implementacion:**
- **Publisher:** Vote Service (Java/Spring Kafka) publica al topic `votes`
- **Subscriber:** Worker (Go/Sarama) consume del topic
- El publisher no conoce ni depende de los consumidores
- Extensible: se podrian agregar consumidores de analytics, notificaciones o audit log sin modificar Vote

**Beneficio:** Bajo acoplamiento, escalabilidad horizontal y resiliencia (si un consumidor falla, los mensajes permanecen en Kafka).

### 3.4 Gateway Aggregation / API Gateway

**Definicion:** Punto de entrada unico que enruta peticiones a los microservicios y maneja preocupaciones transversales.

**Implementacion:**
- NGINX Ingress Controller como gateway
- Enrutamiento por hostname: `vote.example.com` → Vote Service, `result.example.com` → Result Service
- Manejo centralizado de TLS, rate limiting y CORS
- Configuracion declarativa via Kubernetes Ingress resources con Kustomize overlays por ambiente

**Beneficio:** Simplifica la experiencia del cliente y centraliza preocupaciones transversales.

### 3.5 Immutable Infrastructure (Build-Once, Deploy-Anywhere)

**Definicion:** Las imagenes se construyen una sola vez con tag inmutable y se promueven entre ambientes sin reconstruir.

**Implementacion:**
- Imagenes taggeadas con SHA del commit: `vote:sha-abc12345`
- La misma imagen exacta va de staging a produccion
- Configuracion inyectada en runtime via ConfigMaps (variables no sensibles) y Secrets (credenciales)
- **DaemonSet Prepuller:** Pre-descarga imagenes en TODOS los nodos antes del deploy
- `imagePullPolicy: IfNotPresent` elimina tiempos de pull durante rollout

**Beneficio:** Garantia de paridad entre ambientes, deploys en ~1-6s para Go/Node.js, rollbacks instantaneos.

### Interaccion entre Patrones

Los 5 patrones trabajan juntos:
1. **API Gateway** enruta las peticiones al lado correcto del **CQRS**
2. El **Command side** del CQRS produce eventos usando **Pub/Sub**
3. Los eventos se almacenan en el **Event Log** (Event Sourcing)
4. Los **Subscribers** construyen las vistas materializadas para el **Query side**
5. **Immutable Infrastructure** garantiza deploys consistentes y rapidos para todos los servicios

---

## 4. Diagrama de Arquitectura

### 4.1 Arquitectura General

La arquitectura del sistema se compone de:

- **GitLab:** Repositorio, CI/CD pipeline, Container Registry
- **GCP/GKE:** Cluster de Kubernetes con 4 nodos e2-medium en us-central1
- **Namespaces:** `staging` y `production` en el mismo cluster (aislamiento logico)
- **DaemonSet:** Image prepuller en namespace `default` para pre-caching en todos los nodos

### 4.2 Flujo de Datos

```
Browser → POST /vote → Vote Service (Java :8080)
  → produce → Kafka (topic: votes)
    → consume → Worker (Go)
      → UPSERT → PostgreSQL
        → SELECT (cada 1s) → Result Service (Node.js :80)
          → WebSocket → Browser (Results)
```

### 4.3 Recursos Kubernetes por Servicio

| Recurso | Vote | Result | Worker |
|---------|------|--------|--------|
| Deployment | Si | Si | Si |
| Service (ClusterIP) | :8080 | :80 | - |
| HPA | 1-5 replicas | 1-5 replicas | - |
| Ingress | vote.example.com | result.example.com | - |
| ConfigMap (compartido) | app-config | app-config | app-config |
| Secret (compartido) | app-secrets | app-secrets | app-secrets |

### 4.4 Decisiones de Arquitectura

| Decision | Justificacion |
|----------|---------------|
| Pipeline unificado (vs child pipelines) | Simplifica gestion y visibilidad |
| Kustomize (vs Helm) | YAML puros, mas simple y transparente |
| Kaniko (vs Docker-in-Docker) | Sin modo privilegiado, builds mas seguros |
| Image pre-caching (DaemonSet) | Deploys en ~1-6s, rollbacks instantaneos |
| Namespace-based environments | Costo reducido (un solo cluster) |
| Workload Identity | Sin service account keys, menor privilegio |

---

## 5. Pipeline de Desarrollo

### 5.1 Estructura

El pipeline unificado en `.gitlab-ci.yml` tiene 6 etapas:

**Test → Build → Cache → Deploy → Release → Rollback**

### 5.2 Etapas

#### Stage 1: Test (solo en Merge Requests)

| Job | Servicio | Que hace |
|-----|----------|----------|
| `test-vote` | Java | `mvn compile` + `mvn test` |
| `test-result` | Node.js | `npm install` + `eslint` + `npm test` |
| `test-worker` | Go | `go vet` + `staticcheck` + `go test -race` |
| `test-docker-build` | Todos | Verifica que los 3 Dockerfiles compilen con Kaniko |

#### Stage 2: Build (dev y main)

Construye 3 imagenes Docker en paralelo con **Kaniko** (sin Docker daemon ni modo privilegiado) y las sube al **GitLab Container Registry** con tag `sha-XXXXXXXX`.

- Cache de layers en el registry (`--cache-repo`)
- Builds en paralelo (~25-38s cada uno)

#### Stage 3: Cache

Actualiza el DaemonSet `image-prepuller` con `kubectl patch` para forzar la descarga de las nuevas imagenes en TODOS los nodos del cluster.

- Duracion: ~55-65s
- Al terminar, todos los nodos tienen las imagenes cacheadas

#### Stage 4: Deploy

**deploy-staging (automatico en `dev`):**
1. Inyecta imagenes SHA en `k8s/overlays/staging/kustomization.yaml` via `printf`
2. `kubectl apply -k k8s/overlays/staging`
3. Anota deployments con metadata (SHA, pipeline URL, actor)
4. Espera rollout de los 3 deployments en paralelo

**promote-production (manual en `main`):**
1. Lee el tag de la imagen corriendo en staging
2. Re-cachea imagenes en todos los nodos
3. Aplica `k8s/overlays/production` con el mismo tag exacto
4. No reconstruye imagenes

#### Stage 5: Release

Calcula siguiente semver, genera changelog, crea tag y GitLab Release via API.

#### Stage 6: Rollback (manual)

```bash
kubectl rollout undo deployment/vote -n $NAMESPACE
kubectl rollout undo deployment/result -n $NAMESPACE
kubectl rollout undo deployment/worker -n $NAMESPACE
```

### 5.3 Reglas de Ejecucion

| Evento | Test | Build | Cache | Deploy Staging | Deploy Prod |
|--------|------|-------|-------|----------------|-------------|
| MR creado/actualizado | Si | No | No | No | No |
| Push a `dev` | No | Si | Si | Si (auto) | No |
| Push a `main` | No | Si | Si | No | Si (manual) |

### 5.4 Tiempos Medidos

| Metrica | Tiempo |
|---------|--------|
| Build (3 servicios paralelo) | ~38s |
| Cache images (todos los nodos) | ~55-65s |
| Deploy Worker (Go) | ~1-4s |
| Deploy Result (Node.js) | ~3-6s |
| Deploy Vote (Spring Boot) | ~39-69s |
| Rollback | ~2.5s |

### 5.5 Estructura Kustomize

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
│   └── prepuller-daemonset.yaml
├── overlays/
│   ├── staging/
│   │   ├── kustomization.yaml     # ConfigMap + Secret generators
│   │   └── patches.yaml
│   └── production/
│       ├── kustomization.yaml
│       └── patches.yaml
```

**Funcionamiento:**
1. `base/` define los manifiestos sin configuracion de ambiente
2. `overlays/` agrega namespace, ConfigMaps, Secrets y patches por ambiente
3. En deploy time, se inyecta la seccion `images:` con los tags SHA correctos
4. `kubectl apply -k k8s/overlays/staging` aplica todo de una vez

---

## 6. Pipeline de Infraestructura

El pipeline de Terraform se ejecuta automaticamente cuando hay cambios en `terraform/**`:

### 6.1 Etapas

| Etapa | Que hace | Trigger |
|-------|----------|---------|
| **Validate** | `terraform fmt -check` + `terraform validate` | MR o push a main |
| **Plan Staging** | Genera plan, guarda como artefacto (3 dias) | MR o push a main |
| **Plan Prod** | Genera plan, guarda como artefacto (3 dias) | MR o push a main |
| **Apply Staging** | Aplica el plan de staging | Manual (solo en main) |
| **Apply Prod** | Aplica el plan de produccion | Manual (requiere staging primero) |

### 6.2 Seguridad

- `terraform apply` siempre requiere aprobacion manual
- Staging se aplica primero, produccion depende de staging exitoso
- Los planes son artefactos con 3 dias de retencion
- Service account de GitLab CI tiene roles de minimo privilegio
- State almacenado en GCS con versionamiento

---

## 7. Implementacion de Infraestructura

### 7.1 Terraform (Infrastructure as Code)

La infraestructura esta modularizada en 4 modulos:

#### Modulo VPC (`modules/vpc/`)
- VPC custom con subnet
- Rangos secundarios para pods y services
- Cloud NAT para salida a internet
- Firewall rules para trafico interno

#### Modulo GKE (`modules/gke/`)
- Cluster privado (nodos sin IP publica)
- Workload Identity habilitado
- Node pool con autoscaling (e2-medium)
- Auto-repair y auto-upgrade
- VPC-native networking

#### Modulo Artifact Registry (`modules/artifact-registry/`)
- Repositorio Docker
- Politicas de limpieza (10 versiones, 7 dias para untagged)

#### Modulo IAM (`modules/iam/`)

| Service Account | Roles | Proposito |
|-----------------|-------|-----------|
| `gke-nodes-{env}` | logging.logWriter, monitoring.metricWriter, artifactregistry.reader | Nodos GKE |
| `gitlab-ci-{env}` | container.developer, artifactregistry.writer, storage.admin | GitLab CI/CD |

### 7.2 Especificaciones por Ambiente

| Parametro | Staging | Production |
|-----------|---------|------------|
| Machine type | e2-medium | e2-medium |
| Nodos | 4 (autoscaling 1-2/zona) | 4 |
| Subnet | 10.10.0.0/24 | 10.20.0.0/24 |
| Region | us-central1 | us-central1 |

### 7.3 Cluster GKE

- **Nombre:** microservices-demo-staging
- **Nodos:** 4 nodes e2-medium (8 vCPUs, 16 GB total)
- **Namespaces:** staging, production, default (DaemonSet prepuller), ingress-nginx
- **Health:** 100% healthy, 100% up to date

### 7.4 Kubernetes — Recursos Desplegados

**Staging:**
- 5 pods: kafka, postgresql, vote, result, worker (todos 1/1 Running)
- 4 services: kafka (:9092), postgresql (:5432), vote (:8080), result (:80)
- 5 deployments, 2 HPAs (vote, result)

**Production:**
- 3 pods: vote, result, worker (todos 1/1 Running)
- Recursos reducidos: vote 100m CPU, result/worker 50m CPU
- 2 HPAs con minReplicas: 1

---

## 8. Demostracion en Vivo

### 8.1 App Funcionando

Se demostro la aplicacion corriendo en staging:
1. Acceso a la pagina de votacion (Vote Service en puerto 8080)
2. Votacion por "Tacos" — voto procesado por Kafka → Worker → PostgreSQL
3. Resultados actualizados en tiempo real via WebSocket en la pagina de resultados (Result Service en puerto 80)

### 8.2 Cambio en el Pipeline

Se realizo un cambio en vivo en el codigo del Result Service:
1. Se modifico el titulo de la pagina de resultados en `result/views/index.html`
2. Se hizo commit y push a la rama `dev`
3. El pipeline se disparo automaticamente en GitLab
4. Se observo el pipeline pasando por las etapas: build (3 imagenes en paralelo) → cache → deploy a staging

### 8.3 Rollback

Se demostro un rollback con:
```bash
kubectl rollout undo deployment/result -n staging
```
El rollback se completo en ~2.5 segundos, revirtiendo al deployment anterior instantaneamente gracias a que Kubernetes mantiene el historial de revisiones y las imagenes ya estan cacheadas en los nodos.

---

## 9. Documentacion

Toda la documentacion del proyecto reside en el directorio `docs/` del repositorio:

| Documento | Contenido |
|-----------|-----------|
| `ARCHITECTURE.md` | Diagramas de arquitectura, flujo de datos, recursos K8s, decisiones |
| `BRANCHING_STRATEGY.md` | Estrategias GitFlow y Trunk-Based, reglas de proteccion |
| `CLOUD_PATTERNS.md` | 5 patrones cloud con diagramas, implementacion y beneficios |
| `PIPELINE_GUIDE.md` | 6 etapas del pipeline, variables, estructura Kustomize, depuracion |
| `TERRAFORM_GUIDE.md` | Modulos, ambientes, configuracion, operaciones comunes |
| `README.md` | Resumen del proyecto, quick start, estructura |

---

## 10. Conclusiones

- Se implemento un pipeline CI/CD completo con el paradigma **build-once, deploy-anywhere**, garantizando que la misma imagen que se prueba en staging es la que llega a produccion.
- El uso de **Kaniko** elimina la necesidad de Docker-in-Docker, resultando en builds mas seguros.
- El **DaemonSet prepuller** logra deploys de ~1-6s para Go/Node.js al tener las imagenes pre-cacheadas en todos los nodos.
- **Kustomize** con overlays permite mantener manifiestos base limpios y personalizar por ambiente sin templates complejos.
- Los 5 patrones cloud (CQRS, Event Sourcing, Pub/Sub, Gateway, Immutable Infrastructure) trabajan juntos de forma cohesiva para construir un sistema desacoplado, escalable y observable.
- La infraestructura gestionada con **Terraform** y modulos reutilizables permite reproducir ambientes de forma consistente.
- Los rollbacks instantaneos (~2.5s) proporcionan una red de seguridad rapida ante errores en produccion.
