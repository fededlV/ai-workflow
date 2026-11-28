# Specification: `013-workflow-telemetry-and-context-guard`

- **Change ID:** `013-workflow-telemetry-and-context-guard`
- **Status:** `Approved` (by `fede`, `2026-11-28`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `bin/ai-delegate`, `bin/ai-workflow`, `bin/lib/doctor.py`, and `policies/context-budgets.json`)
- **Surfaces:** `policies/context-budgets.json`, `bin/lib/doctor.py`, `bin/lib/telemetry.py`, `bin/lib/metrics.py`, `bin/ai-delegate`, `bin/ai-workflow`, `tests/validate_schemas.py`, `tests/verify_budgets.py`, `tests/test_telemetry_budgets.sh`, `tests/run_all.sh`, `GLOSSARY.md`
- **IDs Covered:** `E-02`, `E-03`, `E-04`
- **Target Release:** `v3.x` (Wave 2)
- **Related ADRs:** `docs/adr/0002-pack-and-profile-architecture.md`

---

## 1. Problem & Objective

1. **No empirical feedback loop (`E-02`):** Model routing (`sdlc-model-router`) and Tier thresholds have no local, privacy-safe task telemetry or project DORA metrics summary.
2. **Hardcoded / Antigravity-only context footprint thresholds (`E-03`):** `bin/lib/doctor.py` currently hardcodes a `25`-skill threshold in `P-06` and only scans `~/.gemini/config/{skills,plugins}` (not Claude Code enabled plugin/skill roots), while `tests/verify_budgets.py` hardcodes `MAX_TOTAL_GLOBAL_BYTES = 10000` (and `MAX_BYTES = 24000` per file) without a shared, schema-validated policy file.
3. **Suite cleanliness & isolation (`E-04`):** `tests/run_all.sh` must isolate telemetry and Python bytecode (`PYTHONDONTWRITEBYTECODE=1`) and snapshot/verify fixed state targets at start and exit so running the full suite never pollutes `$HOME` or the repo working tree.

**Objective:** Add a schema-validated `policies/context-budgets.json` (wiring dual-agent skill/MCP WARN thresholds into `doctor` `P-06` while keeping `verify_budgets.py` hard only on bytes), strictly local metadata-only telemetry (`~/.local/state/ai-workflow/telemetry.jsonl`, atomic locked 180-day rotation per `OQ-6`), `ai-workflow metrics` (routing + DORA summary), and sandboxed `tests/run_all.sh` verification.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **Context Footprint Budgets (`E-03`):**
    - `policies/context-budgets.json` (`schema_version: 1`, `max_global_rule_bytes: 10000`, `max_global_skills_warn: 25`, `max_global_mcps_warn: 5`) validated for required integer keys in `tests/validate_schemas.py --policies`.
    - `bin/lib/doctor.py` (`P-06`, NOT a duplicate `E-03` check): reads `max_global_skills_warn` and `max_global_mcps_warn` from `policies/context-budgets.json`. Counts skills across Antigravity (`~/.gemini/config/skills`, `~/.gemini/config/plugins/*/skills`) AND Claude Code (`~/.claude/skills` + **enabled** plugins listed in `~/.claude/settings.json` `enabledPlugins` under `~/.claude/plugins/cache/` — explicitly excluding uninstalled `~/.claude/plugins/marketplaces/`). Duplicate-name overlap checks run **per agent** (never flagging cross-agent parity). Emits `P-06` `WARN` (exit `3` when zero `FAIL`s) with plugin breakdown embedded in the `P-06` message (`plugins=<name>:<count>,...`).
    - `tests/verify_budgets.py`: reads `max_global_rule_bytes` (default `10000`) from `policies/context-budgets.json` for its hard byte cap; skill and MCP limits remain strictly WARN-only in `doctor` and **never** fail `verify_budgets.py`.
  - **Local-Only Metadata Telemetry (`E-02`, per resolved `OQ-6`):**
    - `bin/lib/telemetry.py`: append-only JSONL writer with strict closed allowlist schema:
      `{"timestamp", "project_hash", "spec", "task", "tier", "agent", "model", "prompt_id", "iterations", "verifier_findings", "escaped_defect", "exit_code"}`.
      - `project_hash = sha256(str(Path(repo_root).resolve()))[:16]`.
      - Free-text identifiers (`spec`, `task`, `prompt_id`) are sanitized to `[A-Za-z0-9._/-]` and reject leading `/`, `~`, or `..` (preventing host-path leakage).
      - State directory precedence: `AI_WORKFLOW_STATE_DIR` → `$XDG_STATE_HOME/ai-workflow` → `~/.local/state/ai-workflow`.
      - Opt-out: `AI_WORKFLOW_TELEMETRY=off` writes nothing.
      - Concurrency-safe 180-day rotation: acquires advisory `fcntl.flock` on `<state_dir>/.telemetry.lock`, prunes records older than `AI_WORKFLOW_TELEMETRY_RETENTION_DAYS` (default `180`), writes to a temp file in `<state_dir>`, and atomically `os.replace`s `telemetry.jsonl`.
      - Non-fatal invariant: any telemetry write error logs a warning to `stderr` and **never** alters `ai-delegate`'s exit code.
      - Prompt Retro contract: Prompt Retro may read `telemetry.jsonl` read-only and **never** writes to `~/.local/state`.
    - `bin/ai-delegate`: adds optional `--tier <1|2|3>` and `--findings <int>` flags, validates them upfront (invalid `--tier` or non-integer `--findings` exits `2` `USAGE_ERROR` before running or writing anything), and invokes `bin/lib/telemetry.py` on both `--record-only` and completed delegations.
  - **Metrics & DORA CLI (`E-02`):**
    - `bin/lib/metrics.py` + `ai-workflow metrics [--project <path>] [--since <N>d] [--json]`:
      - `--since` must match `^\d+d$` (invalid format or unknown flag exits `2`).
      - Missing or empty `telemetry.jsonl` exits `0` with zeroed JSON/text summary; malformed JSONL lines are skipped with a `WARN` on `stderr` and counted in `malformed_lines`.
      - Closed JSON output keys: `window_days`, `total_tasks`, `malformed_lines`, `per_tier` (mapping `"Tier 1"|"Tier 2"|"Tier 3"|"unspecified"` → `{"count", "avg_iterations", "total_findings"}`), and `dora` (`{"releases_counted", "deployment_frequency_per_week", "lead_time_hours_median", "incidents_counted", "change_failure_rate", "mttr_hours_median"}`).
      - Release tags matched by glob `v*` in the `--since` window (zeroed/null outside a git repo).
      - Incident records parsed from `docs/sre/incidents/*.md` YAML frontmatter (`detected_at`, `resolved_at` ISO-8601 UTC, `caused_by_release: true|false`).
  - **Sandboxed Master Suite (`E-04`):**
    - `tests/run_all.sh` exports `PYTHONDONTWRITEBYTECODE=1` and `AI_WORKFLOW_TELEMETRY=off`, snapshots `git status --porcelain` and SHA-256 hashes of a fixed file list (`~/.local/state/ai-workflow/telemetry.jsonl`, `~/.claude/settings.json`, `~/.claude/CLAUDE.md`, `~/.gemini/GEMINI.md`, `~/.gemini/config/hooks.json`) at startup, and asserts zero drift in an `EXIT` trap.
    - `GLOSSARY.md` additions: `Local Workflow Telemetry`, `Context Footprint Budget`, `DORA Metrics`.
- **Out of Scope:**
  - Any network egress, SaaS analytics, or storing prompt text / source code / secrets.

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- `policies/context-budgets.json` is the single source of truth for global rule byte cap (`verify_budgets.py`) and dual-agent skill/MCP WARN caps (`doctor.py` `P-06`).
- `bin/ai-delegate` delegates telemetry serialization strictly to `bin/lib/telemetry.py` (`python3 -I -B`) under a closed allowlist with advisory file locking and atomic replacement.

---

## 4. Acceptance Criteria (Falsifiable)

- **`S13.1` (Local-Only Privacy-Safe Telemetry, Validation & Locked 180-Day Rotation):**
  - **Given:** `ai-delegate --record-only --tier 2 --findings 1` run with `AI_WORKFLOW_STATE_DIR=<tmp>`.
  - **When:** Inspecting `<tmp>/telemetry.jsonl`, invalid flag invocations (`--tier 9`, `--findings abc`), and `bin/lib/telemetry.py`.
  - **Then:** Record contains ONLY the 12 allowlisted keys (zero prompt text/secrets/raw paths; `project_hash` is 16-hex SHA-256 prefix); invalid `--tier`/`--findings` exit `2` without writing; `AI_WORKFLOW_TELEMETRY=off` writes nothing; appending over a fixture containing a 200-day-old + 5-day-old record prunes the 200-day entry via locked atomic replace; unwritable `AI_WORKFLOW_STATE_DIR` preserves `ai-delegate`'s exit code `0`; static check confirms `bin/lib/telemetry.py` has zero network imports/commands (`urllib`, `http.client`, `socket`, `requests`, `curl`, `wget`, `nc`, `/dev/tcp`).
- **`S13.2` (Metrics & DORA Exact Fixture Assertions + Error Contracts):**
  - **Given:** A fixture `telemetry.jsonl` (10 tasks: 4 Tier 1, 4 Tier 2, 2 Tier 3, plus 1 malformed line) and temp git repo with 2 `v*` release tags and 2 `docs/sre/incidents/*.md` files (1 with `caused_by_release: true`, 2h MTTR; 1 with `caused_by_release: false`, 4h MTTR).
  - **When:** `ai-workflow metrics --project <tmp_repo> --since 30d --json` runs (plus empty-log, non-git-dir, and invalid `--since bogus` cases).
  - **Then:** Fixture run exits `0` with exact JSON values (`total_tasks == 10`, `malformed_lines == 1`, `per_tier["Tier 2"].count == 4`, `dora.releases_counted == 2`, `dora.incidents_counted == 2`, `dora.change_failure_rate == 0.5`, `dora.mttr_hours_median == 3.0`); empty/missing log exits `0` with `total_tasks == 0`; non-git dir exits `0` with `releases_counted == 0`; invalid `--since bogus` exits `2`.
- **`S13.3` (Dual-Agent Context Footprint Guard, Marketplace Exclusion & Hard-Byte-Only `verify_budgets.py`):**
  - **Given:** `policies/context-budgets.json` (`max_global_skills_warn: 25`, `max_global_mcps_warn: 5`) and a clean fixture `$HOME` (zero FAIL checks) containing 40 skills across Antigravity + enabled Claude plugins PLUS 30 uninstalled decoy skills under `~/.claude/plugins/marketplaces/` and 2 same-named skills across both agents.
  - **When:** `ai-workflow doctor --global --json` and `python3 tests/verify_budgets.py` run.
  - **Then:** `doctor` exits `3` (`WARN`) with `id: "P-06"`, reporting `40` skills (NOT `70`), zero cross-agent false duplicate warnings, and `plugins=` breakdown in the message; `verify_budgets.py` still exits `0` (hard cap on bytes only); `validate_schemas.py --policies` rejects non-integer or missing keys in `context-budgets.json`.
- **`S13.4` (Zero Side-Effect Master Suite Snapshot):**
  - **Given:** `tests/run_all.sh` exporting `PYTHONDONTWRITEBYTECODE=1` and `AI_WORKFLOW_TELEMETRY=off` with startup/exit snapshot verification over `git status --porcelain` and the fixed target file list.
  - **When:** `bash tests/run_all.sh` runs.
  - **Then:** Exits `0` with identical `git status --porcelain` and identical fixed-target hashes before and after.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules; actively monitors and prevents dual-agent context bloat.
- **Privacy:** 100% local (`~/.local/state/ai-workflow/`), opt-out supported, zero code/prompt/secret payload stored, zero network calls.

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: security (telemetry must never log prompt contents, raw paths with secrets, or transmit externally; concurrent rotation must not drop records; budget guard must never break CI on warn-only skill counts)`. Mitigated by closed allowlist schema, `fcntl.flock` + `os.replace`, static no-network check, non-fatal writes, and `S13.1`–`S13.4` regression tests.
- **Rollback:** Revert `policies/context-budgets.json`, `bin/lib/{telemetry,metrics}.py`, `ai-delegate`/`ai-workflow` hooks; remove `~/.local/state/ai-workflow/telemetry.jsonl`.
- **Tests to add (`tests/`):**
  - `tests/test_telemetry_budgets.sh`: verifies `S13.1`–`S13.3` (created in `T1` and registered in `tests/run_all.sh`); `S13.4` enforced directly by `tests/run_all.sh` startup/exit snapshot.

---

## 7. Open Questions (Resolved)

- **OQ-6 (Resolved `2026-11-27` in `docs/roadmap/open-questions.md`):** Metadata-only local JSONL (`~/.local/state/ai-workflow/telemetry.jsonl`), 180-day rotation, opt-out via `AI_WORKFLOW_TELEMETRY=off` approved.
