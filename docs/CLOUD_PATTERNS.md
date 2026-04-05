# Patrones de Diseno Cloud

Este proyecto implementa 5 patrones de diseno cloud nativos:

---

## 1. CQRS (Command Query Responsibility Segregation)

### Descripcion

CQRS separa las operaciones de escritura (commands) de las operaciones de lectura (queries) en modelos independientes, permitiendo optimizar cada lado de forma independiente.

### Implementacion en el Proyecto

```mermaid
graph LR
    subgraph "Command Side (Escritura)"
        B[Browser] -->|POST /vote| VS[Vote Service<br/>Java :8080]
        VS -->|produce| K[Kafka]
        K -->|consume| W[Worker<br/>Go]
        W -->|INSERT/UPDATE| PG[(PostgreSQL)]
    end

    subgraph "Query Side (Lectura)"
        PG -->|SELECT| RS[Result Service<br/>Node.js :80]
        RS -->|WebSocket| B2[Browser]
    end
```

**Command side (escritura):**
- Vote Service recibe votos via HTTP POST
- Los votos se envian a Kafka como eventos
- Worker consume los eventos y escribe en PostgreSQL
- Optimizado para alto throughput de escritura

**Query side (lectura):**
- Result Service lee directamente de PostgreSQL
- Consulta cada 1 segundo: `SELECT vote, COUNT(id) FROM votes GROUP BY vote`
- Emite resultados via WebSocket
- Optimizado para lecturas rapidas y tiempo real

### Beneficios

- Cada lado escala independientemente (HPAs separados para vote y result)
- El lado de escritura puede usar colas para manejar picos de carga
- El lado de lectura puede usar cache o replicas de lectura
- Diferentes modelos de datos optimizados para cada operacion

---

## 2. Event Sourcing

### Descripcion

Event Sourcing almacena el estado de la aplicacion como una secuencia de eventos inmutables. En vez de guardar solo el estado actual, se guardan todos los eventos que llevaron a ese estado.

### Implementacion en el Proyecto

```mermaid
graph TB
    subgraph "Event Log (Kafka)"
        E1["Event 1: {id: voter1, vote: a}"]
        E2["Event 2: {id: voter2, vote: b}"]
        E3["Event 3: {id: voter1, vote: b}"]
        E4["Event 4: {id: voter3, vote: a}"]
    end

    subgraph "Materialized View (PostgreSQL)"
        MV["votes table:<br/>voter1 → b<br/>voter2 → b<br/>voter3 → a<br/><br/>Tally: a=1, b=2"]
    end

    E1 --> MV
    E2 --> MV
    E3 --> MV
    E4 --> MV
```

**Como funciona:**
- Cada voto es un evento inmutable en el topic `votes` de Kafka
- Los eventos nunca se eliminan, solo se agregan (append-only)
- Worker construye la vista materializada (tabla `votes` en PostgreSQL) consumiendo el stream
- Si PostgreSQL se pierde, se puede reconstruir re-procesando todos los eventos de Kafka

**Codigo del Worker (Go):**
```go
// UPSERT: Si el voter ya voto, actualiza su voto
sqlStatement := `INSERT INTO votes (id, vote) VALUES ($1, $2)
                 ON CONFLICT (id) DO UPDATE SET vote = $2`
```

### Beneficios

- Auditoria completa: cada voto queda registrado
- Replay: reconstruir estado desde los eventos
- Temporal queries: ver el estado en cualquier punto del tiempo
- Desacoplamiento: nuevos consumidores pueden procesar el mismo stream

---

## 3. Gateway Aggregation / API Gateway

### Descripcion

Un unico punto de entrada que enruta las peticiones a los microservicios correspondientes, manejando preocupaciones transversales como TLS, rate limiting y CORS.

### Implementacion en el Proyecto

```mermaid
graph TB
    subgraph "External"
        CLIENT[Browser/Client]
    end

    subgraph "Kubernetes Cluster"
        ING[NGINX Ingress Controller<br/>Gateway]

        ING -->|vote.example.com| VOTE[Vote Service<br/>:8080]
        ING -->|result.example.com| RESULT[Result Service<br/>:80]

        VOTE --> K[Kafka]
        K --> W[Worker]
        W --> PG[(PostgreSQL)]
        PG --> RESULT
    end

    CLIENT -->|HTTPS| ING
```

**Configuracion via Kubernetes Ingress (Kustomize):**
- Hosts separados: `vote-staging.example.com`, `result-staging.example.com`
- Enrutamiento basado en host con Ingress resources
- TLS termination en el Ingress
- Configuracion por ambiente via Kustomize overlays

**Ejemplo de Ingress (k8s/base/vote-ingress.yaml):**
```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: vote
spec:
  rules:
    - host: vote.example.com
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: vote
                port:
                  number: 8080
```

### Beneficios

- Simplifica la experiencia del cliente (endpoint unificado)
- Centraliza preocupaciones transversales (TLS, CORS, rate limiting)
- Configuracion declarativa via Kustomize overlays por ambiente
- Abstrae la topologia interna de servicios

---

## 4. Pub/Sub (Publisher/Subscriber)

### Descripcion

El patron Pub/Sub desacopla los productores de mensajes de los consumidores usando un broker de mensajes intermediario. Los publishers envian mensajes a un topic sin saber quien los consume.

### Implementacion en el Proyecto

```mermaid
graph TB
    subgraph "Publisher"
        VS[Vote Service<br/>Java/Spring Kafka]
    end

    subgraph "Message Broker (Kafka)"
        T["Topic: votes<br/>Partition 0"]
    end

    subgraph "Current Subscribers"
        W[Worker<br/>Go/Sarama]
    end

    subgraph "Future Subscribers (extensible)"
        AN[Analytics Consumer]
        NT[Notification Consumer]
        AU[Audit Log Consumer]
    end

    VS -->|publish| T
    T -->|subscribe| W
    T -.->|subscribe| AN
    T -.->|subscribe| NT
    T -.->|subscribe| AU
```

**Publisher (Vote Service - Java):**
- Usa Spring Kafka para producir mensajes al topic `votes`
- No conoce ni depende de los consumidores

**Subscriber (Worker - Go):**
- Usa la libreria Sarama para consumir del topic `votes`
- Consume desde la particion 0 del topic

### Beneficios

- Bajo acoplamiento entre servicios
- Escalabilidad horizontal via consumer groups
- Extensibilidad: agregar consumidores sin modificar productores
- Resiliencia: si un consumidor falla, los mensajes permanecen en Kafka

---

## 5. Immutable Infrastructure (Build-Once, Deploy-Anywhere)

### Descripcion

Las imagenes de contenedor se construyen UNA sola vez con un tag inmutable (SHA del commit) y se promueven entre ambientes sin reconstruir. La configuracion se inyecta en runtime via ConfigMaps y Secrets.

### Implementacion en el Proyecto

```mermaid
graph LR
    subgraph "Build Stage (una vez)"
        BUILD[Kaniko Build] -->|push| REG[GitLab Container Registry<br/>vote:sha-abc123<br/>result:sha-abc123<br/>worker:sha-abc123]
    end

    subgraph "Cache Stage"
        REG -->|pre-pull| DS[DaemonSet Prepuller<br/>en TODOS los nodos]
    end

    subgraph "Deploy Staging"
        REG -->|same image| STG[Staging<br/>+ ConfigMap staging<br/>+ Secret staging]
    end

    subgraph "Promote Production"
        REG -->|same image| PROD[Production<br/>+ ConfigMap prod<br/>+ Secret prod]
    end
```

**Artefactos inmutables:**
- Imagenes taggeadas con SHA del commit: `vote:sha-abc12345`
- Nunca se reconstruyen para otro ambiente
- La misma imagen exacta se promueve de staging a production

**Configuracion inyectada en runtime:**
```yaml
# k8s/overlays/staging/kustomization.yaml
configMapGenerator:
  - name: app-config
    literals:
      - KAFKA_BOOTSTRAP_SERVERS=kafka.staging:9092
      - DATABASE_HOST=postgresql.staging
secretGenerator:
  - name: app-secrets
    literals:
      - DATABASE_PASSWORD=okteto
```

**Pre-caching con DaemonSet:**
- Un DaemonSet con initContainers fuerza la descarga de imagenes en TODOS los nodos
- `imagePullPolicy: IfNotPresent` en los deployments asegura cero pull durante rollout
- Resultado: deploys en ~1-6s para Go/Node.js (JVM tarda ~40s por startup)

### Beneficios

- Garantia de que lo que se prueba en staging es exactamente lo que va a produccion
- Deploys rapidos (~1s) al tener imagenes pre-cacheadas
- Rollbacks instantaneos via `kubectl rollout undo` (revision anterior ya cacheada)
- Configuracion desacoplada del codigo

---

## Interaccion entre Patrones

```mermaid
graph TB
    subgraph "CQRS"
        CMD["Command Side"]
        QRY["Query Side"]
    end

    subgraph "Event Sourcing"
        ES["Event Log (Kafka)"]
    end

    subgraph "Pub/Sub"
        PUB["Publisher (Vote)"]
        SUB["Subscriber (Worker)"]
    end

    subgraph "API Gateway"
        GW["Ingress Controller"]
    end

    subgraph "Immutable Infrastructure"
        IMM["Build Once → Deploy Anywhere"]
    end

    GW -->|route /vote| CMD
    GW -->|route /result| QRY
    CMD -->|produce events| ES
    ES -->|consume events| QRY
    PUB -.->|implements| CMD
    SUB -.->|implements| ES
    IMM -.->|deploys all| GW
```

Los 5 patrones trabajan juntos:
1. **API Gateway** enruta las peticiones al lado correcto del **CQRS**
2. El **Command side** del CQRS produce eventos usando **Pub/Sub**
3. Los eventos se almacenan en el **Event Log** (Event Sourcing)
4. Los **Subscribers** construyen las vistas materializadas para el **Query side**
5. **Immutable Infrastructure** garantiza deploys consistentes y rapidos para todos los servicios
