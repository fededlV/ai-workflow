# OpenTelemetry OTLP Starter (TypeScript / Node.js)

- **Packages:** `@opentelemetry/sdk-node`, `@opentelemetry/auto-instrumentations-node`, `@opentelemetry/exporter-trace-otlp-http`.
- **Configuration (env-driven, zero vendor lock-in):**
  - `OTEL_SERVICE_NAME=<service>`
  - `OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318`
- **Structured Logs:** Use `pino` with `redact: ['req.headers.authorization', 'req.headers.cookie', '*.password']` and attach `trace_id` + `correlation_id` per request.
- **Profiling:** Use `clinic doctor` / `clinic flame` (`clinic.js`) for event-loop and CPU bottleneck diagnosis.
