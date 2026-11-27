# syntax=docker/dockerfile:1.7
FROM golang:1.23-alpine@sha256:8d0a5f6c3e4f1a2b3456789012cdefab3456789012cdefab3456789012cdefab AS builder
WORKDIR /build
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /out/app ./cmd/app

FROM gcr.io/distroless/static-debian12:nonroot@sha256:9e1b6a7d4f502b3c4567890123defabc4567890123defabc4567890123defabc AS runtime
LABEL org.opencontainers.image.title="go-service" \
      org.opencontainers.image.description="Hardened distroless non-root Go runtime" \
      org.opencontainers.image.source="https://example.invalid/repo" \
      org.opencontainers.image.licenses="MIT"
WORKDIR /app
COPY --from=builder --chown=nonroot:nonroot /out/app /app/app
USER nonroot:nonroot
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD ["/app/app", "--healthcheck"]
EXPOSE 8080
ENTRYPOINT ["/app/app"]
