# OpenTelemetry OTLP Starter (Java / JVM)

- **Instrumentation:** Attach the OpenTelemetry Java Agent (`-javaagent:opentelemetry-javaagent.jar`) or Spring Boot Micrometer OTLP bridge.
- **Configuration (env-driven, zero vendor lock-in):**
  - `OTEL_SERVICE_NAME=<service>`
  - `OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318`
- **Structured Logs:** Emit JSON via Logback/Log4j2 with MDC `trace_id` and `correlation_id`; mask credentials and PII patterns in a dedicated converter.
- **Profiling:** Use `async-profiler` (`asprof -d 30 -f flame.html <pid>`) for low-overhead CPU and allocation flamegraphs.
