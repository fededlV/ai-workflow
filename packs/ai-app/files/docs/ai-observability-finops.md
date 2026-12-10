# GenAI Observability & FinOps Guide

Instrument every LLM call with standardized telemetry and hard cost/latency guardrails before scaling traffic.

## 1. OpenTelemetry GenAI Semantic Conventions
Emit one span per model invocation using standard `gen_ai.*` attributes:
- `gen_ai.system`: provider identifier (e.g., `openai`, `anthropic`, `gcp.vertex_ai`).
- `gen_ai.request.model` / `gen_ai.response.model`: pinned snapshot ID requested and served.
- `gen_ai.usage.input_tokens` / `gen_ai.usage.output_tokens`: exact token counts for billing reconciliation.
- `gen_ai.request.max_tokens`, `gen_ai.request.temperature`, `gen_ai.response.finish_reasons`: debugging and drift detection.
- Custom business tags: `app.feature`, `app.prompt_version`, `app.tenant_tier` (never raw user PII).

## 2. Latency & Quality SLOs
Track streaming and non-streaming percentiles separately:
- **TTFT (Time to First Token):** target `p95 <= 1200ms` for interactive chat; alert when TTFT doubles baseline.
- **TPOT (Time per Output Token) & End-to-End p95:** enforce explicit wall-clock timeouts and `max_tokens` ceilings per route.
- **Structured Output Parse Rate:** alert if schema validation retries exceed `2%` of requests.

## 3. FinOps & Cost Guardrails
- **Per-Tenant Quotas:** enforce sliding-window token and USD budgets per tenant/user before dispatching upstream calls.
- **Prompt Caching & Context Hygiene:** place static system instructions and few-shot blocks first for prefix cache hits; trim conversation history deterministically.
- **Model Routing & Fallbacks:** route classification/extraction to small fast models; reserve frontier models for complex synthesis; define fallback models with pinned snapshot IDs.
- **Cost Attribution:** compute estimated USD per 1k requests from `gen_ai.usage.*` and enforce `max_cost_usd_per_1k_requests` in `evals/product/eval-config.json`.

## 4. Zero-PII Logging Policy
- Never log raw user prompts, completions, or retrieved documents in production logs or traces by default.
- If trace sampling is required for debugging, scrub direct PII first, store in an encrypted opt-in bucket with a short TTL (`<= 14d`), and gate access by role.
