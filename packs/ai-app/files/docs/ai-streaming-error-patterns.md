# Full-Stack AI Streaming & Error Resilience Patterns

Design every LLM endpoint to stream predictably, cancel cleanly, and degrade safely under provider faults.

## 1. Streaming Transport (SSE / `ReadableStream`)
- Prefer Server-Sent Events (`text/event-stream`) or newline-delimited JSON over `ReadableStream` with `Cache-Control: no-cache, no-transform` and `X-Accel-Buffering: no`.
- Emit typed event frames (`delta`, `tool_status`, `citation`, `done`, `error`) so clients render incremental UI state without brittle string parsing.
- Send periodic heartbeat comments (`: ping`) on long tool runs to prevent proxy idle timeouts.

## 2. End-to-End Cancellation (`AbortController`)
- Bind the client request `AbortSignal` to the server route handler and forward it to the upstream LLM SDK call.
- Immediately abort upstream generation when the browser tab closes, the user clicks Stop, or the request deadline expires—preventing runaway token billing.
- Persist partial assistant messages only when explicitly marked `status: "cancelled"` so downstream context stays consistent.

## 3. Structured Outputs & Partial Validation
- Use provider native structured-output / JSON-schema modes whenever available.
- Validate final payloads with a strict schema validator (`zod` / `pydantic`) on the server before returning or triggering side effects; bound repair retries to `<= 1`.

## 4. Retries, Circuit Breakers & Error Envelopes
- Retry **only** transient provider errors (`429`, `500`, `502`, `503`, `529`) with exponential backoff + jitter and honor `Retry-After`.
- **Never** automatically retry non-idempotent tool executions; require idempotency keys on mutating tools.
- Trip a circuit breaker to a pinned fallback model or deterministic degraded response when upstream error rates spike.
- Return **RFC 9457** (`application/problem+json`) error payloads (`type`, `title`, `status`, `detail`, `instance`, `retryable`)—never leak provider API keys, raw system prompts, or upstream stack traces.
