# Specification: `011-observability-sre-and-performance`

- **Change ID:** `011-observability-sre-and-performance`
- **Status:** `Draft`
- **Tier:** `Tier 2` (SRE/observability/performance templates, skill, and read-only prompts; zero High-Risk Surfaces mutated)
- **IDs Covered:** `C-09`, `C-10`, `B-06`, `E-04` (partial)
- **Target Release:** `v3.x`
- **Related ADRs:** `docs/adr/0002-pack-and-profile-architecture.md`

---

## 1. Problem & Objective

1. **Minimal operational readiness (`C-09`, `B-06`):** `sdlc-release-and-observability` stops at pre-release checks and rollback. Projects lack structured JSON logging (with correlation IDs and PII redaction), OpenTelemetry starters, `/healthz` + `/readyz` contracts, SLI/SLO error budgets, symptom-based alerting, runbooks, and blameless postmortems.
2. **No performance & scale guardrails (`C-10`):** Performance NFRs have no standardized load-test (`k6`), frontend budget (`Lighthouse CI`), N+1 review checklist, or per-language profiling guide.

**Objective:** Add SRE/Observability and Performance templates, checklists, and read-only review prompts as modular assets loaded on demand by `api`/`web` packs.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **Observability & SRE (`C-09`, `B-06`):**
    - Standard health contract (`/healthz` liveness + `/readyz` dependency readiness) and structured JSON logging rules (correlation ID, level, timestamp, zero PII).
    - OpenTelemetry starter snippets for `lang-python` (FastAPI), `lang-ts` (Node), `lang-go`, `lang-java`.
    - Templates under `templates/docs/sre/`: `slo-spec.md` (SLIs, SLOs, error budget policy, symptom-based alerts), `runbook.md`, `postmortem-blameless.md`, and `incident-response.md` (SEV1–SEV4, roles, comms).
  - **Performance & Scale (`C-10`):**
    - `k6` load/stress test starter template (`packs/api/perf/smoke-load.js`) linked to spec NFR p95 latency budgets.
    - `Lighthouse CI` config template (`packs/web/perf/lighthouserc.json`) with Core Web Vitals budgets.
    - Profiling reference guides (`pprof` for Go, `py-spy` for Python, `clinic.js` for Node, `async-profiler` for Java) + N+1 query detection items in `prompts/reviewer/perf-sre-review.md` (`v1`, `<= 60` lines).
    - Explicit trigger rule: load tests mandatory before scaling or touching critical high-traffic endpoints.
- **Out of Scope:**
  - Hosting or provisioning Prometheus/Grafana/Datadog infrastructure (templates emit standard OpenTelemetry OTLP so any backend works).

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- Both Antigravity and Claude Code use `prompts/reviewer/perf-sre-review.md` (enforced `plan` mode via `policies/role-permissions.json`) and reference `templates/docs/sre/*` via `sdlc-release-and-observability` (concise pointer, zero duplication).

**Proposed `GLOSSARY.md` additions:** `SLI/SLO Error Budget`, `Blameless Postmortem`, `Performance Budget`.

---

## 4. Acceptance Criteria (Falsifiable)

- **`S11.1` (SRE Templates Completeness):**
  - **Given:** `templates/docs/sre/{slo-spec,runbook,postmortem-blameless,incident-response}.md`.
  - **When:** `tests/test_sre_perf.sh` runs.
  - **Then:** All 4 templates exist, are non-empty, and contain required sections (SLI/SLO/Error Budget, Symptom Alerts, SEV1–SEV4 matrix, Blameless Timeline & Action Items).
- **`S11.2` (Performance Templates Syntax):**
  - **Given:** `packs/web/perf/lighthouserc.json` and `packs/api/perf/smoke-load.js`.
  - **When:** Validated by `jq` and `tests/test_sre_perf.sh`.
  - **Then:** Valid JSON/JS; `smoke-load.js` enforces p95 latency threshold check; `lighthouserc.json` enforces LCP/CLS/INP budgets.
- **`S11.3` (Prompt Schema & Zero Budget Impact):**
  - **Given:** `prompts/reviewer/perf-sre-review.md`.
  - **When:** `python3 tests/validate_schemas.py` and `python3 tests/verify_budgets.py` run.
  - **Then:** Both exit `0`; `+0` lines added to `GLOBAL_RULES.md`.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules.
- **Privacy/PII:** Structured logging templates explicitly enforce PII scrubbing/redaction.

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: untested-paths (k6/Lighthouse CI templates could drift from latest tool flags)`. Mitigated by pinning major versions and documenting verification in pack tests.
- **Rollback:** Revert templates and prompt commits; zero runtime side effects.
- **Tests to add (`tests/`):**
  - `tests/test_sre_perf.sh`: verifies `S11.1`–`S11.3`.

---

## 7. Open Questions

- None blocking.
