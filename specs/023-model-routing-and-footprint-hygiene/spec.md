# Specification: `023-model-routing-and-footprint-hygiene`

- **Change ID:** `023-model-routing-and-footprint-hygiene`
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `policies/model-routing.json`, `policies/context-budgets.json`, `bin/ai-delegate`)
- **Surfaces:** `policies/model-routing.json`, `policies/context-budgets.json`, `bin/ai-delegate`, `bin/lib/doctor.py`, `plugins/sdlc-studio/skills/sdlc-model-router/SKILL.md`, `prompts/**/*.md`, `GLOSSARY.md`, `CHANGELOG.md`, `tests/validate_schemas.py`, `tests/verify_budgets.py`, `tests/test_t2_ai_delegate.sh`, `tests/test_review_runner.sh`, `tests/test_doctor.sh`, `tests/test_telemetry_budgets.sh`, `tests/test_agent_security.sh`, `tests/test_model_routing.sh`, `tests/run_all.sh`, `~/.gemini/config/plugins/context7` (human-only cleanup)
- **Product Brief:** `N/A (Deferred from Spec 022 Out of Scope; Phase 2 of symmetric multi-agent governance roadmap)`
- **Status:** `Approved`
- **Approved By:** `Federico de la Vega`
- **Approval Date:** `2026-12-17`
- **Review Gate:** `auto`
- **Baseline Commit:** `b529a42fb7a39f4b48fb54301b322221592a5705`
- **Created:** `2026-12-17`

---

## 1. Objective

Four concrete model-routing and context-footprint gaps remain after Spec 022:

1. **No machine-readable model routing policy:** `bin/ai-delegate` accepts `--model` and `--effort`, and `bin/lib/review_runner.py` passes `--tier <2|3>`, yet neither resolves deterministic tier/role defaults when `--model` is omitted. Delegated reviews and workers fall back to whatever default model happens to be active in the user's CLI.
2. **Retired model names in active skills, prompt metadata, glossary, and tests:** `plugins/sdlc-studio/skills/sdlc-model-router/SKILL.md`, 16 `prompts/**/*.md` `model_targets` frontmatter headers, `GLOSSARY.md`, and `tests/test_t2_ai_delegate.sh` still reference retired `Argon` (`gemini-4-argon*`) and `3.8 Flash` (`gemini-3.8-flash`) instead of the verified Antigravity and Claude Code models (`Gemini 4 Hydrogen`, `Gemini 4 Carbon`, `Gemini 4 Neon`, `Orchestrator`, `Claude Sonnet 5.5`, `Claude Opus 5.5`).
3. **Inaccurate Antigravity plugin/MCP accounting in `doctor.py`:** `bin/lib/doctor.py` scans only `*/.mcp.json` (missing `*/mcp_config.json` used by real Antigravity plugins such as `context7` and `gentle-ai-engram`) and ignores `enabled: false` in `~/.gemini/config/config.json`. As a result, `P-03` misses duplicate/stale `context7` plugin registrations while `P-06` inflates skill counts with `194` skills from 10 disabled Antigravity plugins (`238` reported vs `44` actually enabled).
4. **Missing skill and MCP bloat checks in `tests/verify_budgets.py`:** `tests/verify_budgets.py` checks global rule bytes/lines only; it does not enforce repo-wide skill size caps or active MCP/skill footprint limits from `policies/context-budgets.json`.

**Outcome:** A schema-validated `policies/model-routing.json` drives deterministic default `--model`/`--effort` routing (and retired-model rejection) in `bin/ai-delegate`, active skills/prompt `model_targets`/glossary/tests are scrubbed of `Argon`/`3.8 Flash`, `bin/lib/doctor.py` accurately inspects `~/.gemini/config/config.json` enabled plugins and both `.mcp.json`/`mcp_config.json` (including stale duplicate `context7` artifacts), and `tests/verify_budgets.py` enforces repo skill size caps plus active MCP/skill footprint hygiene without breaking `doctor.py`'s existing `WARN` (`exit 3`) contract.

---

## 2. Assumptions & Preconditions

Empirically verified on this machine on `2026-12-17`:

- `A1` **(Verified `agy models` & `claude` CLI model contracts):**
  - `agy models` returns: `gemini-4-hydrogen-{low,medium,high,xhigh}` (fast/all-plans executor), `gemini-4-carbon-{low,medium,high}` (frontier intermediate), `gemini-4-neon-{low,medium,high,xhigh}` (flagship Gemini reasoning model), `gemini-pro-orchestrator` (Carbon orchestrator), and `gemini-pro-orchestrator-neon` (Neon orchestrator). Standalone `Argon` is retired; `gemini-4-{hydrogen,carbon,neon}-*` encodes effort directly in the model ID, so policy-resolved Gemini commands omit `--effort` (`effort: null`).
  - `claude --help` accepts `--model <alias|name>` (`sonnet`, `opus`, `fable`, or full IDs `claude-sonnet-5-5`, `claude-opus-5-5`, `claude-fable-5-2`) and `--effort <low|medium|high|xhigh|max>`.
- `A2` **(`review_runner.py` already passes `--tier` to `ai-delegate`):** In `bin/lib/review_runner.py:369-370`, every `review challenge` and `review audit` invocation already passes `--prompt-id <architect/spec-challenge|reviewer/adversarial-diff-review>` and `--tier <2|3>` to `bin/ai-delegate` without `--model`. Placing policy resolution inside `bin/ai-delegate` gives `review_runner.py` deterministic flagship model routing automatically with zero edits to `PROTECTED_PATHS` (`bin/lib/review_runner.py`).
- `A3` **(Current `sdlc-studio` skill sizes & retired prompt metadata):** All 8 skills under `plugins/sdlc-studio/skills/*/SKILL.md` currently range from `18` to `49` lines (`1,483` to `2,614` bytes; `16,166` bytes total). Caps of `max_skill_lines: 60`, `max_skill_bytes: 4000`, and `max_sdlc_skills_total_bytes: 24000` give headroom for Spec 024 while blocking unbounded skill bloat. Exactly `16` prompt files under `prompts/**/*.md` currently list `gemini-4-argon*` or `gemini-3.8-flash` in their YAML `model_targets` header (zero in version bodies).
- `A4` **(Antigravity plugin layout & `context7` duplicate state):** Antigravity plugins under `~/.gemini/config/plugins/<name>/` declare MCP servers in `mcp_config.json` (and legacy `.mcp.json`). Plugin enabled/disabled state lives in `~/.gemini/config/config.json` under `.plugins.<name>.enabled` (boolean; absent means enabled, matching local symlinked plugins `sdlc-studio` and `gentle-ai-engram`). On this machine, `~/.gemini/config/plugins/context7/` is installed on disk (`enabled: false` in `config.json`) with `mcp_config.json` declaring `"context7"` and a stale `~/.gemini/antigravity/mcp/context7_context7/` cache dir alongside the canonical `"context7"` entry in `~/.gemini/config/mcp_config.json`.
- `A5` **(`doctor.py` <-> `verify_budgets.py` exit-code contract):** `bin/lib/doctor.py:375-391` invokes `tests/verify_budgets.py`, discards stderr on exit `0`, and turns any non-zero exit code into `BUDGETS: FAIL` (`doctor` exit `1`). Existing `tests/test_doctor.sh` (`S2.3b` 30 skills > 25, `S2.3d` duplicate MCP) requires `doctor --global` to exit `3` (`WARN`, `summary.fail == 0`). Therefore, soft footprint warnings emit `WARN:` on stderr and exit `0` in default `verify_budgets.py` mode (while `doctor.py`'s own `P-03`/`P-06` checks surface them visibly), escalating to exit `1` only when `--strict-footprint` is passed; hard caps (global rule bytes/lines, repo skill size caps, and hard per-agent MCP ceiling `max_global_mcps_fail: 8`) always exit `1`.
- `A6` **(Security & boundary constraints):** `bin/ai-delegate` reads `policies/model-routing.json` from `$AI_WF_ROOT/policies/model-routing.json` via `python3 -I -B`, ignoring `AI_WORKFLOW_POLICIES_DIR` at runtime (matching `role-permissions.json`; note `AI_WORKFLOW_ROOT` remains the test/install root override). Live `$HOME/.gemini/config/` cleanup (`context7`) is strictly `Route: human-only`. Historical ADRs (`docs/adr/0001-*.md`), completed `specs/001..022/`, `CHANGELOG.md`, and `docs/roadmap/` are historical records and are NOT scrubbed of historical `Argon`/`3.8 Flash` mentions.

---

## 3. Acceptance Criteria (Deterministic & Falsifiable)

### `S23.1`: Canonical `policies/model-routing.json` & Schema Validation
- **`S23.1a` (`policies/model-routing.json` structure & ladder):**
  - **Given:** Repository file `policies/model-routing.json` (`schema_version: 1`).
  - **When:** Parsed as JSON.
  - **Then:** It defines:
    - `agents.gemini.known_models`: the 13 verified Antigravity model IDs from `A1` (`gemini-4-hydrogen-{low,medium,high,xhigh}`, `gemini-4-carbon-{low,medium,high}`, `gemini-4-neon-{low,medium,high,xhigh}`, `gemini-pro-orchestrator`, `gemini-pro-orchestrator-neon`).
    - `agents.gemini.retired_models`: `["gemini-4-argon-low", "gemini-4-argon-medium", "gemini-4-argon-high", "gemini-4-argon", "gemini-pro-orchestrator-argon", "gemini-3.8-flash", "3.8 Flash"]`.
    - `agents.claude.known_models`: `["sonnet", "opus", "fable", "claude-sonnet-5-5", "claude-opus-5-5", "claude-fable-5-2"]`; `agents.claude.retired_models`: list of strings (initially `[]`).
    - `role_class_map`: exact 11 keys matching `policies/role-permissions.json` (`builder`, `qa`, `tech-writer`, `devops` -> `"builder"`; `reviewer`, `architect`, `ux`, `product`, `sre`, `dba`, `release-manager` -> `"verifier"`).
    - `routes["1"|"2"|"3"]["builder"|"verifier"|"orchestrator"]["gemini"|"claude"]` with `{"model": <str>, "effort": <str|null>}` (where `orchestrator` entries are **advisory** metadata for `sdlc-orchestrator` and docs; `ai-delegate` routes `builder` and `verifier` classes via `role_class_map`):
      - Tier 1: `builder`/`orchestrator` -> `gemini`: `gemini-4-hydrogen-low` (`null`), `claude`: `sonnet` (`low`); `verifier` -> `gemini`: `gemini-4-hydrogen-medium` (`null`), `claude`: `sonnet` (`medium`).
      - Tier 2: `builder` -> `gemini`: `gemini-4-carbon-medium` (`null`), `claude`: `sonnet` (`medium`); `verifier` -> `gemini`: `gemini-4-neon-high` (`null`), `claude`: `opus` (`high`); `orchestrator` -> `gemini`: `gemini-pro-orchestrator` (`null`), `claude`: `sonnet` (`medium`).
      - Tier 3: `builder` -> `gemini`: `gemini-4-carbon-high` (`null`), `claude`: `sonnet` (`high`); `verifier` -> `gemini`: `gemini-4-neon-high` (`null`), `claude`: `opus` (`high`); `orchestrator` -> `gemini`: `gemini-pro-orchestrator-neon` (`null`), `claude`: `opus` (`medium`).
- **`S23.1b` (`tests/validate_schemas.py --policies` enforcement & existing fixture integrity):**
  - **Given:** `tests/validate_schemas.py --policies` (and default full mode).
  - **When:** Run against repo `policies/` and isolated mutated `AI_WORKFLOW_POLICIES_DIR` fixtures.
  - **Then:**
    - Valid `policies/model-routing.json` exits `0` and includes `model-routing.json` in the PASS summary.
    - Missing `model-routing.json`, wrong `schema_version`, missing/unknown tier/role_class/agent, `role_class_map` keys != `REQUIRED_ROLES`, invalid `effort` (not `null` and not in `none|low|medium|high|xhigh|max`), a route `model` absent from `known_models`, or any route `model` matching `retired_models` (case-insensitive) exits `1` with a specific `FAIL: model-routing.json:` message on stderr.
    - Existing negative policy fixtures in `tests/test_telemetry_budgets.sh` and `tests/test_agent_security.sh` include valid sibling policies (`model-routing.json`, `context-budgets.json`, `mcp-allowlist.json`) and assert the exact expected `FAIL:` reason for their target rule (never passing due to a missing `model-routing.json`).

### `S23.2`: Deterministic Policy Model Resolution & Retired-Model Guard in `bin/ai-delegate`
- **`S23.2a` (Automatic resolution when `--tier` is provided and `--model` is omitted):**
  - **Given:** `bin/ai-delegate <agent> --prompt-id <role/task> --tier <1|2|3> --dry-run "<prompt>"` without `--model`.
  - **When:** Executed for `gemini` (`agy`) and `claude` across mapped and unmapped roles.
  - **Then:**
    - `reviewer/adversarial-diff-review` or `architect/spec-challenge` on `--tier 3` (or `2`): `gemini` compiles `--model gemini-4-neon-high` (no `--effort`); `claude` compiles `--model opus --effort high`.
    - `builder/tdd-slice` on `--tier 2`: `gemini` compiles `--model gemini-4-carbon-medium`; `claude` compiles `--model sonnet --effort medium`.
    - `builder/hotfix-tier1` on `--tier 1`: `gemini` compiles `--model gemini-4-hydrogen-low`; `claude` compiles `--model sonnet --effort low`.
    - **Explicit `--effort <e>` with omitted `--model`:**
      - For `claude`: caller's `--effort <e>` overrides the policy effort.
      - For `gemini`: because policy Gemini models encode effort as a `-<level>` suffix (`gemini-4-{hydrogen,carbon,neon}-<level>`), if `<base>-<e>` exists in `agents.gemini.known_models`, `bin/ai-delegate` selects `<base>-<e>` and omits `--effort` from `agy` argv (e.g., `--tier 3 --effort low` on `reviewer/*` compiles `--model gemini-4-neon-low`, never `--model gemini-4-neon-high --effort low`); if no matching suffixed model exists in `known_models` (e.g., `--effort max`), `bin/ai-delegate` exits `2` with `DELEGATE_ERROR: unsupported effort '<e>' for policy Gemini model '<m>'`.
    - **Unmapped prompt role with `--tier`:** If `PROMPT_ROLE` is not in `role_class_map` (e.g., `foo/sample`), emit one `WARN: MODEL_ROUTING_UNMAPPED_ROLE: role '<role>'` on stderr, leave `MODEL` and `EFFORT` unset, and continue.
    - When BOTH `--tier` and `--model` are omitted, `MODEL` and `EFFORT` remain unset (backward compatible).
    - `review_runner.py` (`review challenge` / `review audit`) automatically passes the resolved flagship model (`gemini-4-neon-high` for Gemini, `opus` + `--effort high` for Claude) and records that resolved model in `handoff.md` (`Delegation Sessions`).
- **`S23.2b` (Explicit `--model` override, retired-model fail-fast, & pre-side-effect ordering):**
  - **Given:** `bin/ai-delegate` invoked with explicit `--model <m>` (with or without `--worktree <name>`, `--spec`, `--dry-run`, `--record-only`).
  - **When:** `<m>` is a non-retired model vs a retired model (case-insensitive match against `retired_models`, e.g. `gemini-4-argon-high`, `GEMINI-4-ARGON-HIGH`, `gemini-pro-orchestrator-argon`, `3.8 Flash`).
  - **Then:**
    - Resolution and retired-model validation execute **before** sibling worktree creation (`bin/ai-delegate` worktree block) and **before** `handoff.md` session lookup (so resolved `$MODEL` is compared during session resume / model-switch reset).
    - Non-retired explicit `--model` overrides policy routing and does NOT inject policy `effort` (caller's `--effort`, if given, is passed through verbatim).
    - Retired explicit `--model` exits `2` with `DELEGATE_ERROR: retired model '<m>'` on stderr, creates **no** worktree, runs **no** external CLI, and leaves `handoff.md` untouched.
    - `bin/ai-delegate --help` updates `--tier` to mention model routing + telemetry and documents exit `2` for retired models.
- **`S23.2c` (Isolated lookup, malformed policy fail-open, & hardcoded retired-model floor):**
  - **Given:** `AI_WORKFLOW_POLICIES_DIR` pointing to a tampered directory, OR `$AI_WF_ROOT/policies/model-routing.json` missing or malformed (invalid JSON, non-object root, `schema_version != 1`, missing required `agents`/`routes`/`role_class_map` keys, or non-string route `model`).
  - **When:** `bin/ai-delegate` runs with `--tier 2 --dry-run` or with `--model gemini-4-argon-high --dry-run`.
  - **Then:**
    - `AI_WORKFLOW_POLICIES_DIR` is ignored at runtime.
    - On a missing or malformed policy with `--tier`, `bin/ai-delegate` emits one `WARN:` on stderr and proceeds fail-open with unset `MODEL`/`EFFORT` (exit `0` on `--dry-run`).
    - A hardcoded fallback set of retired models inside `bin/ai-delegate` (`gemini-4-argon-low`, `gemini-4-argon-medium`, `gemini-4-argon-high`, `gemini-4-argon`, `gemini-pro-orchestrator-argon`, `gemini-3.8-flash`, `3.8 flash`) guarantees `--model gemini-4-argon-high` STILL exits `2` (`DELEGATE_ERROR: retired model`) even when `model-routing.json` is missing or malformed.

### `S23.3`: Retire `Argon` & `3.8 Flash` from Active Skills, Prompt Metadata, Glossary, and Tests
- **`S23.3a` (Scrub active surfaces):**
  - `plugins/sdlc-studio/skills/sdlc-model-router/SKILL.md` (`<= 35` lines, zero `>= 50`-char duplication against `GLOBAL_RULES.md`) documents the verified ladder (`Hydrogen`, `Carbon`, `Neon`, `Orchestrator`, `Sonnet 5.5`, `Opus 5.5`) and automatic `--tier` resolution from `policies/model-routing.json`, with zero occurrences of `Argon` or `3.8 Flash`.
  - All `16` prompt files under `prompts/**/*.md` update their YAML `model_targets` header (`gemini-4-argon*` -> `gemini-4-neon-high`; `gemini-3.8-flash` -> `gemini-4-hydrogen-low`) without altering any version body (`## vN`) or `current` version.
  - `GLOSSARY.md` replaces `Gemini 4 Argon` with `Gemini 4 Neon` and updates `Director Agent` to reference `Gemini 4 Carbon`/`Neon` (or `Hydrogen` for lightweight Tier 1) and `Claude Sonnet 5.5`.
  - `tests/test_t2_ai_delegate.sh` replaces `gemini-4-argon-high` with `gemini-4-neon-high` in positive tests and adds a negative test asserting `gemini-4-argon-high` exits `2`.
- **`S23.3b` (Automated retired-model regression gate in `tests/validate_schemas.py` — lands in `T3` with the scrub):**
  - **Given:** A helper function `validate_no_retired_models(targets: list[Path])` in `tests/validate_schemas.py`, invoked in default, `--skills`, and `--prompts` modes across `plugins/sdlc-studio/skills/*/SKILL.md`, `prompts/**/*.md`, `GLOBAL_RULES.md`, `rules/*.md`, and `GLOSSARY.md`.
  - **When:** Any scanned target contains a retired model token (`\bArgon\b`, `3\.8\s+Flash`, `gemini-4-argon`, `gemini-3\.8-flash`, case-insensitive).
  - **Then:** `tests/validate_schemas.py` exits `1` naming the offending file and token. Isolated negative tests exercise `validate_no_retired_models` directly against temporary copies of a `SKILL.md`, a prompt file, `GLOSSARY.md`, and `GLOBAL_RULES.md`. Historical `docs/adr/`, `specs/`, `CHANGELOG.md`, and `docs/roadmap/` are excluded.

### `S23.4`: Enabled-Plugin-Aware Duplicate MCP (`context7`) & Skill Footprint in `bin/lib/doctor.py`
- **`S23.4a` (Antigravity `config.json` enabled-state parsing & dual MCP manifest scan):**
  - **Given:** An isolated `$HOME` containing `~/.gemini/config/config.json` (optional) and plugins under `~/.gemini/config/plugins/<name>/` with `.mcp.json` and/or `mcp_config.json`.
  - **When:** `ai-workflow doctor --global --json` runs.
  - **Then:**
    - A plugin `<name>` is treated as disabled **only** when `config.json` parses as a JSON object with `plugins.<name>.enabled === false`; missing/malformed `config.json` or omitted plugin keys default to enabled.
    - `P-03` inspects both `.mcp.json` and `mcp_config.json` (deduplicated per server name per plugin dir) across **enabled** Antigravity plugins plus `~/.gemini/config/mcp_config.json`, `~/.claude.json`, and `~/.claude/settings.json`. If an enabled plugin duplicates a server name from `mcp_config.json` (e.g. `context7`), `P-03` reports `WARN` (`exit 3`, `0 FAIL`).
    - When a **disabled** Antigravity plugin defines an MCP server name that duplicates `~/.gemini/config/mcp_config.json` OR a stale duplicate MCP cache directory exists under `~/.gemini/antigravity/mcp/<name>_<name>` while `<name>` is defined in `~/.gemini/config/mcp_config.json`, `doctor --global` emits check `P-03-STALE` with `status: "WARN"` (`exit 3`, `0 FAIL`) naming the stale plugin/cache. When none exist, `P-03-STALE` reports `PASS`.
- **`S23.4b` (Enabled-plugin-aware `P-06` skill footprint):**
  - **Given:** An isolated `$HOME` where 1 disabled Antigravity plugin (`enabled: false` in `config.json`) contains 40 `SKILL.md` files and enabled plugins + user skills contain 10 `SKILL.md` files.
  - **When:** `ai-workflow doctor --global --json` runs.
  - **Then:** `P-06` counts only enabled plugins (`10/25` skills) and reports `PASS` (exit `0`), noting disabled plugin count separately without counting disabled skills toward bloat or overlaps. Existing `S2.3b` (30 enabled skills -> `WARN`, exit `3`) and `S2.3d` (duplicate MCP -> `WARN`, exit `3`) continue passing unchanged.
- **`S23.4c` (Human-only live `$HOME` `context7` cleanup — `T7`):**
  - After human removal of the unused disabled `context7` Antigravity plugin and stale `~/.gemini/antigravity/mcp/context7_context7/`, live `ai-workflow doctor --global --json` reports `P-03: PASS` and `P-03-STALE: PASS` with zero `context7` duplication.

### `S23.5`: Skill & MCP Bloat Checks in `tests/verify_budgets.py` & `policies/context-budgets.json`
- **`S23.5a` (Extended `policies/context-budgets.json` schema):**
  - Add positive integer keys to `policies/context-budgets.json`:
    - `"max_skill_lines": 60`
    - `"max_skill_bytes": 4000`
    - `"max_sdlc_skills_total_bytes": 24000`
    - `"max_global_mcps_fail": 8`
  - Keep existing keys (`schema_version: 1`, `max_global_rule_bytes: 10000`, `max_global_skills_warn: 25`, `max_global_mcps_warn: 5`). Validate all keys as positive integers in `tests/validate_schemas.py --policies`, with `max_global_mcps_fail >= max_global_mcps_warn`.
- **`S23.5b` (`tests/verify_budgets.py` exact active-MCP sources, hard caps, & soft footprint warnings):**
  - **Active MCP definition per agent** (unique server names counted once per agent; duplicates within an agent recorded separately):
    - **Antigravity:** `~/.gemini/config/mcp_config.json` (`mcpServers`) + enabled plugins (`plugins.<name>.enabled !== false` in `~/.gemini/config/config.json`) under `~/.gemini/config/plugins/*/{mcp_config.json,.mcp.json}`.
    - **Claude Code:** `~/.claude.json` (`mcpServers`) + `~/.claude/settings.json` (`mcpServers`). Per-project `projects.*.mcpServers` and Claude plugin-bundled MCPs are excluded (matching `doctor.py` `P-03`).
  - **Given:** `python3 -B tests/verify_budgets.py [--strict-footprint]` against repo + `$HOME` (respecting `AI_WORKFLOW_PLUGIN_DIR` and `AI_WORKFLOW_POLICIES_DIR` for isolated negative tests, defaulting to `REPO_ROOT`).
  - **Then:**
    - **Hard FAIL (exit `1` in all modes):**
      - Any existing global rule budget/marker/legacy violation.
      - Any `plugins/sdlc-studio/skills/*/SKILL.md` exceeding `max_skill_lines` (`60`) or `max_skill_bytes` (`4000`), or combined `sdlc-studio` skills exceeding `max_sdlc_skills_total_bytes` (`24000`).
      - Either agent individually having `> max_global_mcps_fail` (`8`) unique active MCP servers (boundary tested at `8` PASS vs `9` FAIL).
    - **Soft WARN (`WARN:` on stderr; exit `0` in default mode, exit `1` with `--strict-footprint`):**
      - Combined enabled skills (excluding disabled Antigravity plugins) `> max_global_skills_warn` (`25`).
      - Combined unique active MCP servers across both agents `> max_global_mcps_warn` (`5`).
      - Duplicate active MCP server names within the same agent.
    - Note: Because `doctor.py:381-382` discards `verify_budgets.py` stderr on exit `0`, `doctor`'s own `P-03`/`P-06` checks are the visible user-facing signal in `doctor --global`, while direct `verify_budgets.py` prints `WARN:` and `--strict-footprint` fails closed. Default mode prints a concise `PASS: verify_budgets.py (...)` summary including `sdlc_skills=<N>/<total> B` and `active_mcps=<N>`.

### `S23.6`: Worktree-Safe Pre-Install Regression, `Verify` Audit, & Post-Install Verification
- **`S23.6a` (Pre-install regression — `T6`, before `Verify`):**
  - Inside a `set -euo pipefail` subshell with `PYTHONDONTWRITEBYTECODE=1 AI_WORKFLOW_TELEMETRY=off AI_WORKFLOW_ENGRAM=off`:
    1. `bash -n` on `bin/ai-delegate`, `bin/ai-workflow`, `bin/project-bootstrap`, `install.sh`.
    2. `python3 -B tests/validate_schemas.py`.
    3. All `tests/test_*.sh` (including new `tests/test_model_routing.sh` registered in `tests/run_all.sh`) except `$HOME`-coupled `test_t0_rdd_env.sh`, `test_t4_skills.sh`, and `test_doctor.sh`.
    4. Throwaway-`HOME` run prepared with `HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null`: `verify_budgets.py`, `verify_budgets.py --strict-footprint`, `test_t4_skills.sh`, and `test_doctor.sh` all exit `0`.
    5. Live dry-run proof: `./bin/ai-delegate gemini --prompt-id reviewer/adversarial-diff-review --tier 3 --dry-run "probe"` prints `--model gemini-4-neon-high`; `./bin/ai-delegate claude --prompt-id reviewer/adversarial-diff-review --tier 3 --dry-run "probe"` prints `--model opus --effort high`.
- **`S23.6b` (`Verify` exit audit — outside `tasks.md`):**
  - Commit finalized `tasks.md` (`T1a`–`T6` `[x] done`), set `Current Phase: Verify`, capture `T6` output to `mktemp`, and run `./bin/ai-workflow review audit 023-model-routing-and-footprint-hygiene --reviewer claude --evidence <file>` until `REVIEW_VERDICT: PASS`. Then set `Current Phase: Complete`.
- **`S23.6c` (Post-install live `$HOME` verification — human `T7`):**
  - After merging to `main`, removing unused `context7` Antigravity plugin + stale cache, and running `ai-workflow sync-links`, unmodified `bash tests/run_all.sh` exits `0` (`ALL SUITES PASSED`) and `ai-workflow doctor --global --json` reports `P-03: PASS`, `P-03-STALE: PASS`, `BUDGETS: PASS`.

---

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | `model-routing.json` resolution in `bin/ai-delegate` completes in `< 50ms` (single `python3 -I -B` JSON read); `verify_budgets.py` and `doctor --global` remain `< 1s` on clean fixtures. |
| **Security** | `bin/ai-delegate` ignores `AI_WORKFLOW_POLICIES_DIR` at runtime (matching `role-permissions.json`; `AI_WORKFLOW_ROOT` remains the install/test root override). Retired models fail fast (`exit 2`, backed by a hardcoded fallback list) before worktree creation, `handoff.md` writes, or external CLI invocation. Zero changes to `PROTECTED_PATHS` or `plan`-mode read-only allowlists. |
| **Accessibility** | N/A: CLI, JSON policies, and markdown skills only. |
| **Privacy/PII** | `doctor.py` and `verify_budgets.py` inspect only plugin/MCP names and counts, never printing env values or secret contents. |
| **Availability** | `bin/ai-delegate` fails open with a `WARN` if `model-routing.json` is missing/malformed or a role is unmapped; `doctor.py` tolerates missing or malformed `config.json` without crashing. |
| **Cost** | Deterministic routing keeps Tier 1/2 builders on lightweight/intermediate models (`Hydrogen`/`Carbon`/`Sonnet`) and reserves flagship models (`Neon High`/`Opus High`) for Tier 2/3 verifiers and audits; `+0` bytes added to global rules. |
| **Compatibility** | `ai-delegate` calls without `--tier` and without `--model` remain unchanged. Explicit `--model`/`--effort` overrides policy defaults. Existing `test_doctor.sh` (`S2.3b`/`S2.3d`) exit codes (`3` on `WARN`, `0` fail) remain intact. |

---

## 5. Risks, Edge Cases & Failure Modes

- **Risk 1 (`verify_budgets.py` turning `doctor` warnings into hard `FAIL`):**
  - *Mitigation:* Soft footprint warnings emit `WARN:` on stderr and exit `0` unless `--strict-footprint` is passed (`A5`, `S23.5b`); hard MCP ceiling (`8` unique active MCPs per agent) never triggers on clean or `S2.3d` fixtures.
- **Risk 2 (Invalid or missing `~/.gemini/config/config.json` hiding plugins):**
  - *Mitigation:* Only explicit `plugins.<name>.enabled === false` marks a plugin disabled; missing/malformed `config.json` or omitted keys default to enabled.
- **Risk 3 (Worktree/session side effects on rejected retired models or policy-resolved models):**
  - *Mitigation:* Model resolution and retired-model rejection run before worktree creation (`bin/ai-delegate` line ~383) and before `handoff.md` session lookup (line ~417), tested explicitly in `T2`.
- **Risk 4 (Live checkout symlink mutation during build):**
  - *Mitigation:* Commit the approved spec on `feat/023-model-routing-and-footprint-hygiene`, build in sibling worktree `../ai-workflow-worktrees/spec-023` so live `$HOME` symlinks remain untouched until merge, and keep live `$HOME` `context7` cleanup strictly in human-only `T7`.
- **Risk 5 (Rollback):**
  - *Mitigation:* Revert commits on branch/main and re-run `ai-workflow sync-links`; if needed, re-install `context7` plugin via `agy plugin install`.

---

## 6. Boundaries & Out of Scope

- **In Scope:**
  - `policies/model-routing.json` + schema validation in `tests/validate_schemas.py` + sibling-fixture hardening in `test_telemetry_budgets.sh` and `test_agent_security.sh`.
  - Policy-driven default model/effort resolution (with non-contradictory Gemini effort-suffix mapping, unmapped-role fail-open, pre-worktree retired-model rejection with hardcoded fallback) in `bin/ai-delegate`.
  - Retiring `Argon`/`3.8 Flash` in `sdlc-model-router/SKILL.md`, 16 `prompts/**/*.md` `model_targets`, `GLOSSARY.md`, active test fixtures, and the `validate_no_retired_models()` regression gate in `tests/validate_schemas.py`.
  - Enabled-plugin-aware `P-03`, `P-03-STALE`, and `P-06` checks in `bin/lib/doctor.py` plus human-only live `context7` plugin/cache cleanup (`T7`).
  - Skill size caps (`policies/context-budgets.json`) and active skill/MCP footprint checks (`--strict-footprint`) in `tests/verify_budgets.py`.
- **Out of Scope (Explicitly Deferred per `docs/roadmap/ROADMAP.md` §9):**
  - **`Spec 024`:** Full `codebase-memory-mcp` migration (`>= 0.10.0`), symmetric Claude/Antigravity setup, `codegraph` removal, `rules/codebase-memory-compact.md`, `sdlc-code-intelligence` skill, read-only verifier graph tools, and headless `detect_changes` in `review_runner.py`.
  - **`Spec 025`:** `ai-workflow memory save` CLI adapter for Claude auto mode (bypassing `engram@engram` `updatedInput` conflict), duplicate Engram cleanup in Claude, `policies/ownership.json`, `policies/tool-contracts.json`, and third-party framework upgrade resilience (`gentle-ai`, `engram`, `codebase-memory-mcp`).
  - **`Spec 026`:** `ai-workflow spec lint`, `--run-verify` runner-collected evidence, `--json-schema` structured review outputs, and CLI-enforced phase transitions.
  - Editing `PROTECTED_PATHS` (`bin/lib/review_runner.py`, `bin/lib/review_gate.py`, `hooks/**`), scrubbing historical ADRs/specs/changelogs, or bumping `VERSION`.
