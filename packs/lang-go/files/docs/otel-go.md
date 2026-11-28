# OpenTelemetry OTLP Starter (Go)

- **Packages:** `go.opentelemetry.io/otel`, `go.opentelemetry.io/otel/exporters/otlp/otlptrace/otlptracehttp`, `log/slog`.
- **Configuration (env-driven, zero vendor lock-in):**
  - `OTEL_SERVICE_NAME=<service>`
  - `OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318`
- **Structured Logs:** Emit JSON with `slog.NewJSONHandler` carrying `correlation_id` and `trace_id` from `context.Context`; scrub secrets/PII via `ReplaceAttr`.
- **Profiling:** Expose `net/http/pprof` strictly on a localhost/internal admin port (never public ingress) and capture CPU/heap profiles with `go tool pprof`.
