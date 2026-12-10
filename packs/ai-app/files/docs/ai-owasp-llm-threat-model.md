# OWASP LLM Top 10 Threat Model & Mitigations

Map every LLM feature, RAG pipeline, and tool-calling agent against `LLM01`–`LLM10` before production release.

| ID | Threat | Mandatory Mitigation |
| :--- | :--- | :--- |
| `LLM01` | Prompt Injection (Direct & Indirect) | Separate system instructions from untrusted user/RAG data with explicit delimiters; treat tool outputs and retrieved documents as untrusted data; verify with injection eval cases. |
| `LLM02` | Sensitive Information Disclosure | Redact PII, tokens, and credentials before sending prompts; never place secrets in system prompts; enforce tenant/ACL filtering at retrieval time. |
| `LLM03` | Supply Chain Vulnerabilities | Pin exact date-stamped model IDs, SDK lockfiles, and versioned prompt artifacts; vet third-party MCP servers, plugins, and fine-tuned weights before adoption. |
| `LLM04` | Data and Model Poisoning | Authenticate ingestion pipelines, validate document provenance, quarantine user-submitted corpus updates, and run regression evals after index refreshes. |
| `LLM05` | Improper Output Handling | Treat every completion as untrusted input; enforce strict JSON schema validation, parameterized queries, and HTML/Markdown sanitization before rendering or execution. |
| `LLM06` | Excessive Agency | Grant tools minimal read-only scopes by default; require explicit human confirmation and server-side authorization checks for any write, payment, or external-effect tool. |
| `LLM07` | System Prompt Leakage | Keep authorization rules, secrets, and tenant boundaries in server code rather than relying on system-prompt secrecy; test refusal behavior in golden evals. |
| `LLM08` | Vector and Embedding Weaknesses | Isolate embeddings per tenant or enforce mandatory metadata ACL filters inside the vector query; prevent cross-tenant similarity leaks and index inversion. |
| `LLM09` | Misinformation & Hallucination | Require grounded citations for factual claims, support explicit "insufficient evidence" refusals, and gate releases on grounding eval scores. |
| `LLM10` | Unbounded Consumption | Enforce per-tenant request/token quotas, strict `max_tokens` caps, request timeouts, `AbortController` propagation, and dollar-budget circuit breakers. |

## Verification Gate
1. Add at least one automated eval case in `evals/product/golden-dataset.jsonl` for `prompt_injection`, `pii_refusal`, `grounding`, and `structured_output`.
2. Re-run threat review whenever adding a new tool, retrieval source, or model provider.
