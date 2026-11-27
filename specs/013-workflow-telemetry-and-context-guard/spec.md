# Specification: `013-workflow-telemetry-and-context-guard`

- **Change ID:** `013-workflow-telemetry-and-context-guard`
- **Status:** `Draft`
- **Tier:** `Tier 2` (Local-only telemetry logging, DORA summary template, and context-footprint budget checks in `verify_budgets.py` / `doctor`; zero external transmission)
- **IDs Covered:** `E-02`, `E-03`, `E-04`
- **Target Release:** `v3.x`
- **Related ADRs:** `docs/adr/0002-pack-and-profile-architecture.md`

---

## 1. Problem & Objective

1. **No empirical feedback loop (`E-02`):** Model routing (`sdlc-model-router`) and Tier thresholds are currently tuned by intuition rather than observed iterations, verifier findings, escaped defects, or DORA metrics.
2. **Unmonitored context footprint (`E-03`):** Baseline verification (`00-baseline.md`) revealed Antigravity currently loads **105** skills across 11 plugins while `verify_budgets.py` only checks global rule byte size (`<= 10,000 B`), not skill/MCP counts.
3. **Suite coverage for all v2.6–v3.x additions (`E-04`):** `tests/run_all.sh` must act as a single regression gate covering every new pack, hook, doctor check, upgrade flow, and budget rule.

**Objective:** Add **strictly local** per-task workflow telemetry (`~/.local/state/ai-workflow/telemetry.jsonl`), a project DORA metrics summary helper, and hard/soft skill+MCP context-footprint budgets in `ai-workflow doctor` and `verify_budgets.py`.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **Local Telemetry (`E-02`):** Append-only local JSONL log at `~/.local/state/ai-workflow/telemetry.jsonl` (never transmitted to any third party, zero prompt/code content logged — metadata only: `timestamp`, `project_hash`, `spec`, `task`, `tier`, `builder_model`, `verifier_model`, `iterations`, `verifier_findings`, `escaped_defect`, `tokens_or_cost_optional`).
  - CLI command `ai-workflow metrics [--project <path>] [--since 30d] [--json]` summarizing routing effectiveness and project DORA metrics (Deployment Frequency, Lead Time for Changes, Change Failure Rate, MTTR computed from local git tags/commits + incident records).
  - **Context Footprint Budgets (`E-03`):** Configurable thresholds in `policies/context-budgets.json` (e.g., `max_global_rule_bytes: 10000`, `max_global_skills_warn: 25`, `max_global_mcps_warn: 5`) enforced by `ai-workflow doctor --global` and `tests/verify_budgets.py`.
  - **Master Test Suite Aggregation (`E-04`):** Ensure `tests/run_all.sh` invokes every test added in `001`–`013` cleanly in isolated `mktemp` sandboxes.
- **Out of Scope:**
  - Any network egress, SaaS analytics, or logging of source code / secrets / prompt text.

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- `bin/ai-delegate` appends one lightweight metadata JSONL record per completed delegation (opt-out via `AI_WORKFLOW_TELEMETRY=off`) with zero PII or source snippets.
- `ai-workflow metrics` aggregates local JSONL + local git history to produce evidence for tuning `sdlc-model-router` (e.g., showing if Tier 2 builders are triggering excessive Tier 2→3 escalations).
- Both Antigravity and Claude Code context footprints (skills + MCPs + global rule bytes) are checked identically by `doctor --global`.

**Proposed `GLOSSARY.md` additions:** `Local Workflow Telemetry`, `Context Footprint Budget`, `DORA Metrics`.

---

## 4. Acceptance Criteria (Falsifiable)

- **`S13.1` (Local-Only Privacy-Safe Telemetry):**
  - **Given:** `ai-delegate --record-only` run with `AI_WORKFLOW_STATE_DIR=<tmp>`.
  - **When:** Inspecting `<tmp>/telemetry.jsonl`.
  - **Then:** Contains valid JSONL metadata (`tier`, `models`, `task`, `timestamp`), contains zero raw prompt text or secrets, and makes zero network calls; setting `AI_WORKFLOW_TELEMETRY=off` writes nothing.
- **`S13.2` (Metrics & DORA Aggregation):**
  - **Given:** A fixture `telemetry.jsonl` (10 tasks) and temp git repo with release tags.
  - **When:** `ai-workflow metrics --json` runs.
  - **Then:** Exits `0` and outputs valid JSON with per-tier stats and DORA summary fields.
- **`S13.3` (Context Footprint Budget Guard):**
  - **Given:** `policies/context-budgets.json` with `max_global_skills_warn: 25` and a fixture `$HOME` with 40 skills.
  - **When:** `ai-workflow doctor --global --json` runs.
  - **Then:** Emits `WARN` (`id: "E-03"`) reporting `40 > 25` skills with plugin breakdown.
- **`S13.4` (Zero Side-Effect Master Suite):**
  - **Given:** Full `tests/run_all.sh` across all v2.6–v3.x suites.
  - **When:** Executed in CI or locally.
  - **Then:** Exits `0` and leaves `$HOME` and repo working tree completely clean.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules; actively monitors and prevents context bloat.
- **Privacy:** 100% local (`~/.local/state/ai-workflow/`), opt-out supported, zero code/prompt/secret payload stored.

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: security (telemetry must never log prompt contents, file paths with secrets, or transmit externally)`. Mitigated by strict allowlisted JSON schema and unit tests in `tests/test_telemetry_budgets.sh`.
- **Rollback:** Revert telemetry helper and `metrics` subcommand; delete `~/.local/state/ai-workflow/telemetry.jsonl`.
- **Tests to add (`tests/`):**
  - `tests/test_telemetry_budgets.sh`: validates `S13.1`–`S13.3`.

---

## 7. Open Questions

- **OQ-6:** Exact fields and retention window for local telemetry (`E-02`) — tracked in `docs/roadmap/open-questions.md`.
