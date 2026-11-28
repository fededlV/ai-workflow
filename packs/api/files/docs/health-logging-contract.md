# Health & Structured Logging Contract

## Health Endpoints (/healthz & /readyz)
- **`GET /healthz` (Liveness):** Fast, zero-dependency process check returning `200 {"status":"ok"}`. Never calls external DBs or queues.
- **`GET /readyz` (Readiness):** Verifies critical dependencies (DB, cache, required brokers) with tight timeouts (`<= 1s`); returns `200 {"status":"ready"}` or `503 {"status":"not_ready","checks":{...}}`.

## Structured JSON Logging & PII Redaction
- Emit one JSON object per line to `stdout` with mandatory keys: `timestamp` (RFC 3339 UTC), `level`, `service`, `correlation_id`, `trace_id`, `message`.
- **Zero PII / Secrets:** Scrub `authorization`, `cookie`, `password`, `token`, `api_key`, emails, SSNs, and payment PANs before serialization.
- Propagate W3C `traceparent` / `X-Request-Id` headers across every downstream RPC and async job.
