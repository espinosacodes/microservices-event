# Estrategia de Branching

## Metodologia Agil: Kanban

Se utiliza **Kanban** como metodologia agil, gestionando el trabajo con tablero en GitLab Issues. El flujo continuo de Kanban se adapta naturalmente a un equipo que maneja tanto desarrollo como operaciones, permitiendo priorizar y limitar el trabajo en progreso.

---

## Equipos de Desarrollo: Simplified GitFlow

```mermaid
gitGraph
    commit id: "initial"
    branch dev
    checkout dev
    commit id: "setup"
    branch feature/001-vote-ui
    checkout feature/001-vote-ui
    commit id: "add vote button"
    commit id: "add styles"
    checkout dev
    merge feature/001-vote-ui id: "MR #1"
    branch feature/002-result-ws
    checkout feature/002-result-ws
    commit id: "websocket impl"
    checkout dev
    merge feature/002-result-ws id: "MR #2"
    checkout main
    merge dev id: "Release v1.0"
    branch hotfix/003-fix-crash
    checkout hotfix/003-fix-crash
    commit id: "fix null pointer"
    checkout main
    merge hotfix/003-fix-crash id: "MR #3 → main"
    checkout dev
    merge hotfix/003-fix-crash id: "MR #4 → dev"
```

### Ramas

| Rama | Proposito | Protegida | Despliega a |
|------|-----------|-----------|-------------|
| `main` | Codigo en produccion | Si | Production (manual) |
| `dev` | Integracion de features | Si | Staging (automatico) |
| `feature/<id>-<desc>` | Nuevas funcionalidades | No | - (solo tests en MR) |
| `bugfix/<id>-<desc>` | Correccion de bugs | No | - (solo tests en MR) |
| `hotfix/<id>-<desc>` | Fixes de emergencia | No | Production (urgente) |

### Flujo de Trabajo

1. **Nueva funcionalidad:**
   ```
   git checkout dev
   git checkout -b feature/001-add-vote-animation
   # ... hacer cambios ...
   git push origin feature/001-add-vote-animation
   # Crear MR hacia dev en GitLab
   # Pipeline ejecuta: test-vote, test-result, test-worker, test-docker-build
   ```

2. **Merge a dev → Deploy automatico a staging:**
   ```
   # Al aprobar y mergear el MR a dev:
   # Pipeline ejecuta: build → cache-images → deploy-staging (automatico)
   ```

3. **Release a produccion:**
   ```
   # Crear MR de dev → main en GitLab
   # Pipeline ejecuta: build → cache-images → promote-production (manual)
   # Aprobacion manual requerida en GitLab para deploy a produccion
   ```

4. **Hotfix de emergencia:**
   ```
   git checkout main
   git checkout -b hotfix/003-fix-crash
   # ... corregir ...
   git push origin hotfix/003-fix-crash
   # Crear MR hacia main Y hacia dev
   ```

### Reglas de Proteccion

- **main**: Solo merge via MR, requiere 1 aprobacion, no push directo
- **dev**: Solo merge via MR, requiere 1 aprobacion, no push directo
- Todas las ramas de feature/bugfix/hotfix se eliminan despues del merge

### Que ejecuta el Pipeline segun la rama

| Evento | Test | Build | Cache | Deploy Staging | Deploy Prod |
|--------|------|-------|-------|----------------|-------------|
| MR creado/actualizado | Si | No | No | No | No |
| Push a `dev` | No | Si | Si | Si (auto) | No |
| Push a `main` | No | Si | Si | No | Si (manual) |

---

## Equipo de Operaciones: Trunk-Based Development

```mermaid
gitGraph
    commit id: "initial infra"
    branch infra/001-create-vpc
    checkout infra/001-create-vpc
    commit id: "vpc module"
    commit id: "add NAT"
    checkout main
    merge infra/001-create-vpc id: "MR #1 (plan OK)"
    commit id: "apply staging ✓"
    commit id: "apply prod ✓"
    branch infra/002-gke-autoscaling
    checkout infra/002-gke-autoscaling
    commit id: "update node pool"
    checkout main
    merge infra/002-gke-autoscaling id: "MR #2 (plan OK)"
    commit id: "apply staging ✓ "
    commit id: "apply prod ✓ "
```

### Ramas

| Rama | Proposito | Protegida |
|------|-----------|-----------|
| `main` | Fuente de verdad de infraestructura | Si |
| `infra/<id>-<desc>` | Cambios de infraestructura | No |

### Flujo de Trabajo

1. **Cambio de infraestructura:**
   ```
   git checkout main
   git checkout -b infra/001-add-monitoring
   # ... editar Terraform ...
   git push origin infra/001-add-monitoring
   # Crear MR hacia main
   ```

2. **En el MR:** `terraform plan` se ejecuta automaticamente
3. **Despues del merge:** `terraform apply` requiere aprobacion manual
4. **Orden:** Staging se aplica primero, luego production

### Por que Trunk-Based para Infra?

- Cambios de infraestructura deben ir directo a produccion
- No hay concepto de "staging branch" para Terraform
- Los planes de Terraform son efimeros (3 dias de retencion)
- Aprobacion manual en cada apply protege contra errores
