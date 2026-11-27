# syntax=docker/dockerfile:1.7
FROM eclipse-temurin:21-jdk-alpine@sha256:af2c7b8e50613c4d5678901234efabcd5678901234efabcd5678901234efabcd AS builder
WORKDIR /build
COPY pom.xml ./
COPY src ./src
RUN ./mvnw -B -DskipTests package

FROM eclipse-temurin:21-jre-alpine@sha256:bf3d8c9f61724d5e6789012345fabcde6789012345fabcde6789012345fabcde AS runtime
LABEL org.opencontainers.image.title="java-service" \
      org.opencontainers.image.description="Hardened non-root JVM runtime" \
      org.opencontainers.image.source="https://example.invalid/repo" \
      org.opencontainers.image.licenses="MIT"
RUN addgroup -g 10001 -S app && adduser -u 10001 -S app -G app
WORKDIR /app
COPY --from=builder --chown=10001:10001 /build/target/app.jar /app/app.jar
USER 10001:10001
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD ["java", "-cp", "/app/app.jar", "app.HealthCheck"]
EXPOSE 8080
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75.0", "-jar", "/app/app.jar"]
