# Error & Resolution Log

Track non-trivial build, CI/CD pipeline, infrastructure, runtime, or environment errors encountered during development and how they were resolved.

> **Security Hygiene:** Never paste literal API keys, tokens, passwords, private keys, or raw PII into this log. Redact values before recording.

---

## Summary Index

| ID | Date | Area | Symptom | Root Cause | Resolution | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `ERR-001` | `YYYY-MM-DD` | `ci\|infra\|app` | `<short observable symptom>` | `<root cause>` | `<fix summary>` | `Resolved` |

---

## Entries

### `ERR-001` — `<Short Descriptive Title>`

- **Date:** `YYYY-MM-DD`
- **Area:** `<build | ci-pipeline | docker | infra | runtime | auth | database>`
- **Context / Symptom:** `<What command, stage, or user flow failed and what error was observed>`
- **Root Cause:** `<Why it actually happened>`
- **Resolution:** `<Exact change or configuration fix that resolved it>`
- **Prevention / Follow-up:** `<Test, lint check, doc update, or guardrail added so it does not recur>`
- **Verification:** `<Command or check confirming the fix works>`
