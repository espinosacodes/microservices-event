# =================================================================
# Vote Service — Java/Spring Boot
# Multi-stage build: Maven → Alpine JRE (~180MB final image)
# =================================================================

# --- Build stage ---
FROM maven:3.9.9-eclipse-temurin-22-alpine AS builder

WORKDIR /app

# Cache Maven dependencies (only re-downloads when pom.xml changes)
COPY pom.xml .
RUN mvn dependency:go-offline -B -q

# Build the application
COPY src ./src
RUN mvn clean package -DskipTests -q

# --- Runtime stage ---
# Alpine JRE is ~100MB smaller than jammy JRE
FROM eclipse-temurin:22-jre-alpine

RUN addgroup -S spring && adduser -S spring -G spring

WORKDIR /app

COPY --from=builder /app/target/*.jar app.jar

RUN chown spring:spring app.jar

USER spring:spring

EXPOSE 8080

# -XX:+UseContainerSupport respects container memory limits
# -XX:MaxRAMPercentage=75.0 uses 75% of container memory for heap
ENTRYPOINT ["java", \
  "-XX:+UseContainerSupport", \
  "-XX:MaxRAMPercentage=75.0", \
  "-jar", "/app/app.jar"]
