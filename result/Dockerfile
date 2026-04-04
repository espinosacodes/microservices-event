# =================================================================
# Result Service — Node.js/Express
# Multi-stage build: npm ci → Alpine Node (~60MB final image)
# =================================================================

# --- Build stage: install production dependencies only ---
FROM node:22-alpine AS builder

WORKDIR /app

COPY package*.json ./

RUN npm install --omit=dev && npm cache clean --force

# --- Runtime stage ---
FROM node:22-alpine

# Tini as PID 1 for proper signal handling
RUN apk add --no-cache tini

WORKDIR /app

# Copy only production node_modules from builder
COPY --from=builder /app/node_modules ./node_modules

# Copy application code
COPY . .

ENV PORT=80

EXPOSE 80

# Run as non-root
USER node

ENTRYPOINT ["/sbin/tini", "--"]
CMD ["node", "server.js"]
