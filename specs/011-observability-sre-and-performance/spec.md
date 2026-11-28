# Specification: `011-observability-sre-and-performance`

- **Change ID:** `011-observability-sre-and-performance`
- **Status:** `Approved` (by `fede`, `2026-11-28`)
- **Tier:** `Tier 2` (Pack-scoped SRE/observability/performance templates, concise skill pointer, and read-only review prompt; zero High-Risk Surfaces mutated — does NOT modify `plugins/sdlc-studio/plugin.json`, `plugins/sdlc-studio/agents/*.md`, `policies/**`, `bin/**`, or `hooks/**`)
- **Surfaces:** `packs/api/**`, `packs/web/**`, `packs/lang-python/**`, `packs/lang-ts/**`, `packs/lang-go/**`, `packs/lang-java/**`, `prompts/reviewer/perf-sre-review.md`, `prompts/README.md`, `plugins/sdlc-studio/skills/sdlc-release-and-observability/SKILL.md`, `GLOSSARY.md`, `tests/test_sre_perf.sh`, `tests/run_all.sh`
- **IDs Covered:** `C-09`, `C-10`, `B-06`, `E-04` (partial)
- **Target Release:** `v3.x` (Wave 1)
- **Related ADRs:** `docs/adr/0002-pack-and-profile-architecture.md`

---

## 1. Problem & Objective

1. **Minimal operational readiness (`C-09`, `B-06`):** `sdlc-release-and-observability` stops at pre-release checks and rollback. Projects lack structured JSON logging (with correlation IDs and PII redaction), OpenTelemetry starters, `/healthz` + `/readyz` contracts, SLI/SLO error budgets, symptom-based alerting, runbooks, and blameless postmortems.
2. **No performance & scale guardrails (`C-10`):** Performance NFRs have no standardized load-test (`k6`), frontend lab budget (`Lighthouse CI`), N+1 review checklist, or per-language profiling guide.

**Objective:** Add pack-scoped SRE/Observability and Performance templates, OpenTelemetry starters, checklists, and a read-only review prompt loaded strictly on demand via `packs/api`, `packs/web`, and `packs/lang-*` (zero files added to base `templates/` and `+0` bytes in global rules).

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **Observability & SRE (`C-09`, `B-06`) — Pack-Scoped Exports:**
    - `packs/api/files/docs/health-logging-contract.md`: `/healthz` liveness + `/readyz` dependency readiness contract and structured JSON logging rules (correlation ID, level, timestamp, zero PII scrubbing/redaction).
    - `packs/api/files/docs/sre/{slo-spec,runbook,postmortem-blameless,incident-response}.md`: SLI/SLO error budget policy, symptom-based alerts, operational runbook, blameless postmortem, and SEV1–SEV4 incident response matrix (declared in `packs/api/pack.json` `exports`).
    - OpenTelemetry OTLP starter guides exported by each language pack (`pack.json` `exports`):
      - `packs/lang-python/files/docs/otel-python.md` (FastAPI)
      - `packs/lang-ts/files/docs/otel-ts.md` (Node/TS)
      - `packs/lang-go/files/docs/otel-go.md` (Go)
      - `packs/lang-java/files/docs/otel-java.md` (Java)
    - Concise pointer line in `plugins/sdlc-studio/skills/sdlc-release-and-observability/SKILL.md` referencing `docs/sre/*` and `prompts/reviewer/perf-sre-review.md` (zero duplication vs `GLOBAL_RULES.md`).
  - **Performance & Scale (`C-10`) — Pack-Scoped Exports & Prompt:**
    - `packs/api/files/perf/smoke-load.js` (`k6` ESM load/stress starter enforcing `http_req_duration` `p(95)` latency budget and error-rate threshold, declared in `packs/api/pack.json` `exports`).
    - `packs/web/files/perf/lighthouserc.json` (`Lighthouse CI` config enforcing lab Core Web Vitals budgets aligned with `packs/web/files/docs/web-quality-checklist.md`: `largest-contentful-paint <= 2500ms`, `cumulative-layout-shift <= 0.1`, and `total-blocking-time <= 200ms` as the lab proxy for field `INP < 200ms`, declared in `packs/web/pack.json` `exports`).
    - `prompts/reviewer/perf-sre-review.md` (`v1`, `<= 60` lines) covering N+1 query detection, per-language profiling references (`pprof` Go, `py-spy` Python, `clinic.js` Node, `async-profiler` Java), load-test trigger rule (mandatory before scaling or touching high-traffic endpoints), and SLI/SLO/PII checks + entry in `prompts/README.md`.
    - `GLOSSARY.md` additions: `SLI/SLO Error Budget`, `Blameless Postmortem`, `Performance Budget`.
- **Out of Scope:**
  - Hosting or provisioning Prometheus/Grafana/Datadog infrastructure (templates emit standard OpenTelemetry OTLP).
  - Modifying `plugins/sdlc-studio/plugin.json`, `policies/**`, `bin/**`, or `hooks/**`.

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- Both Antigravity and Claude Code invoke `prompts/reviewer/perf-sre-review.md` under the existing `reviewer` role (`plan` mode already enforced in `policies/role-permissions.json`; zero policy edits required, preserving `Tier 2` classification).
- All SRE, OTel, and performance templates live under `packs/<pack>/files/` and are declared in `pack.json` `exports`, so projects only receive templates for the packs they enable (`+0` footprint for projects without those packs, and verified collision-free by `validate_schemas.py --packs`).

---

## 4. Acceptance Criteria (Falsifiable)

- **`S11.1` (SRE & OTel Pack Exports Completeness):**
  - **Given:** `packs/api/files/docs/sre/{slo-spec,runbook,postmortem-blameless,incident-response}.md`, `packs/api/files/docs/health-logging-contract.md`, and `packs/lang-{python,ts,go,java}/files/docs/otel-{python,ts,go,java}.md`, all declared in their respective `pack.json` `exports`.
  - **When:** `bash tests/test_sre_perf.sh` runs.
  - **Then:** All files exist, are non-empty, and match exact required markdown headings:
    - `slo-spec.md`: `## SLIs & SLOs`, `## Error Budget Policy`, `## Symptom-Based Alerts`
    - `runbook.md`: `## Triage & Diagnostics`, `## Mitigation & Rollback`
    - `postmortem-blameless.md`: `## Timeline`, `## Contributing Factors`, `## Action Items`
    - `incident-response.md`: `## Severity Matrix (SEV1–SEV4)`, `## Roles & Communications`
    - `health-logging-contract.md`: `## Health Endpoints (/healthz & /readyz)`, `## Structured JSON Logging & PII Redaction`
    - All 4 `otel-*.md` files reference `OTLP` and structured correlation IDs.
- **`S11.2` (Offline Performance Templates Syntax & Budget Alignment):**
  - **Given:** `packs/web/files/perf/lighthouserc.json` and `packs/api/files/perf/smoke-load.js`.
  - **When:** Validated offline in `tests/test_sre_perf.sh` using `jq -e` (for JSON) and `node --input-type=module --check < packs/api/files/perf/smoke-load.js` (stdin redirection, avoiding Node v22 `ERR_INPUT_TYPE_NOT_ALLOWED`; skipping with deterministic `SKIP: node not installed` only if `node` is absent; optional `k6`/`lhci` emit deterministic `SKIP: <tool> not installed`).
  - **Then:** Exits `0` (`1` on any failure):
    - `smoke-load.js` passes ESM syntax check via stdin redirection and declares `thresholds` asserting `http_req_duration` `p(95)` and `http_req_failed`.
    - `lighthouserc.json` is valid JSON asserting `largest-contentful-paint` (`maxNumericValue <= 2500`), `cumulative-layout-shift` (`maxNumericValue <= 0.1`), and `total-blocking-time` (`maxNumericValue <= 200`, lab stand-in for field `INP`); numeric thresholds match `packs/web/files/docs/web-quality-checklist.md` after unit conversion (`2.5s == 2500ms`, accepting Lighthouse's inclusive `<=` bound against the checklist's `<` notation).
- **`S11.3` (Schema, Pack Collisions & Zero Budget Impact):**
  - **Given:** `prompts/reviewer/perf-sre-review.md`, updated `pack.json` manifests, and updated `sdlc-release-and-observability/SKILL.md`.
  - **When:** `python3 tests/validate_schemas.py` and `python3 tests/verify_budgets.py` run.
  - **Then:** Both exit `0`; `perf-sre-review.md <= 60` lines; zero pack collisions; zero prose duplication vs `GLOBAL_RULES.md`; `+0` lines/bytes added to global rules.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules; `+0` global skills.
- **Privacy/PII:** `health-logging-contract.md` and `perf-sre-review.md` explicitly enforce PII scrubbing/redaction in structured logs and traces.

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: untested-paths (k6/Lighthouse CI templates could drift from latest tool flags)`. Mitigated by offline syntax/JSON assertions in `tests/test_sre_perf.sh` and pinning standard assertion keys.
- **Rollback:** Revert pack file exports, `prompts/reviewer/perf-sre-review.md`, and `SKILL.md` pointer commits; zero runtime side effects.
- **Tests to add (`tests/`):**
  - `tests/test_sre_perf.sh`: verifies `S11.1`–`S11.3` (exit `0` pass, `1` fail, deterministic `SKIP` for absent optional CLIs) and registered in `tests/run_all.sh`.

---

## 7. Open Questions

- None blocking.
