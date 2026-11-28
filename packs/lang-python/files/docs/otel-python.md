# OpenTelemetry OTLP Starter (Python / FastAPI)

- **Packages:** `opentelemetry-distro`, `opentelemetry-exporter-otlp`, `opentelemetry-instrumentation-fastapi`.
- **Configuration (env-driven, zero vendor lock-in):**
  - `OTEL_SERVICE_NAME=<service>`
  - `OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318`
  - `OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf`
- **Structured Logs:** Inject `trace_id` and `correlation_id` via middleware; redact `Authorization`, `Cookie`, and PII fields before emitting JSON logs.
- **Profiling:** Use `py-spy top --pid <pid>` or `py-spy record -o profile.svg --pid <pid>` for low-overhead production sampling.
