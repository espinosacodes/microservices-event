# =================================================================
# Worker Service — Go (Kafka consumer → PostgreSQL)
# Multi-stage build: Go compiler → Alpine (~15MB final image)
# =================================================================

# --- Build stage ---
FROM golang:1.24.1-alpine AS builder

WORKDIR /app

# Cache Go module downloads
COPY go.mod ./
RUN go mod download

# Build static binary with stripped debug info for smaller size
COPY . .
RUN go mod tidy && \
    CGO_ENABLED=0 GOOS=linux go build \
    -ldflags="-s -w" \
    -o /worker main.go

# --- Runtime stage ---
# Using Alpine instead of scratch for:
#   1. Shell access (required by image-prepuller DaemonSet initContainers)
#   2. CA certificates for TLS connections
#   3. Timezone data
# Adds only ~5MB over scratch
FROM alpine:3.19

RUN apk add --no-cache ca-certificates tzdata

COPY --from=builder /worker /usr/local/bin/worker

ENTRYPOINT ["/usr/local/bin/worker"]
