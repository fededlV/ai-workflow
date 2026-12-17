# Implementation Tasks: `023-model-routing-and-footprint-hygiene`

- **Spec Reference:** `specs/023-model-routing-and-footprint-hygiene/spec.md` (`Status` must be `Approved` before execution)
- **Delivery Strategy:** Bottom-up TDD (`Red -> Green -> Refactor`), reviewable vertical slices (`<= 400` authored changed lines per commit). Execute in sibling worktree `../ai-workflow-worktrees/spec-023` after committing the approved spec.

---

## Task Breakdown

### `T1a`: Create `policies/model-routing.json`, extend `policies/context-budgets.json`, and enforce policy schemas in `tests/validate_schemas.py`
- **Covers Spec IDs:** `S23.1a`, `S23.1b`, `S23.5a`
- **Dependencies:** `None`
- **Route:** `worker`
- **Risk Tier:** `high (policies/**)`
- **Target Modules / Files:**
  - `policies/model-routing.json`
  - `policies/context-budgets.json`
  - `tests/validate_schemas.py`
  - `tests/test_telemetry_budgets.sh`
  - `tests/test_agent_security.sh`
- **Acceptance Criteria:**
  - [ ] `policies/model-routing.json` and extended `policies/context-budgets.json` match `S23.1a` and `S23.5a` exactly.
  - [ ] `tests/validate_schemas.py --policies` validates `model-routing.json` (schema version, known/retired models, effort values, 11 `role_class_map` keys, all tiers/classes/agents) and the new `context-budgets.json` keys (`max_global_mcps_fail >= max_global_mcps_warn`).
  - [ ] Existing negative fixtures in `tests/test_telemetry_budgets.sh` and `tests/test_agent_security.sh` copy valid sibling policies and assert their exact `FAIL:` messages.
- **Verification Command:** `python3 -B tests/validate_schemas.py --policies && bash tests/test_telemetry_budgets.sh && bash tests/test_agent_security.sh`
- **Status:** `[ ] pending`

### `T1b`: Add dedicated policy & budget schema regression suite `tests/test_model_routing.sh` and register in `tests/run_all.sh`
- **Covers Spec IDs:** `S23.1b`, `S23.5a`
- **Dependencies:** `T1a`
- **Route:** `worker`
- **Risk Tier:** `medium`
- **Target Modules / Files:**
  - `tests/test_model_routing.sh`
  - `tests/run_all.sh`
- **Acceptance Criteria:**
  - [ ] Tests verify `validate_schemas.py --policies` passes on valid policies and fails with specific `FAIL:` messages on missing `model-routing.json`, wrong `schema_version`, missing tier/role, retired model in route, unknown model, invalid effort, and `max_global_mcps_fail < max_global_mcps_warn`.
  - [ ] `tests/test_model_routing.sh` is registered in `tests/run_all.sh` and passes GREEN.
- **Verification Command:** `bash tests/test_model_routing.sh`
- **Status:** `[ ] pending`

### `T2`: Wire deterministic model/effort resolution, Gemini effort mapping, and pre-worktree retired-model rejection in `bin/ai-delegate`
- **Covers Spec IDs:** `S23.2a`, `S23.2b`, `S23.2c`
- **Dependencies:** `T1b`
- **Route:** `worker`
- **Risk Tier:** `high (bin/ai-delegate)`
- **Target Modules / Files:**
  - `bin/ai-delegate`
  - `tests/test_t2_ai_delegate.sh`
  - `tests/test_review_runner.sh`
- **Acceptance Criteria:**
  - [ ] RED tests verify: `--tier 1|2|3` without `--model` resolves policy model/effort; Gemini `--tier 3 --effort low` selects `gemini-4-neon-low` without `--effort` and `--tier 3 --effort max` exits `2`; unmapped role `foo/sample` with `--tier 2` warns (`MODEL_ROUTING_UNMAPPED_ROLE`) and leaves model unset; explicit `--model` overrides policy; retired `--model` (including case-insensitive `GEMINI-4-ARGON-HIGH` and `3.8 Flash`, and even with missing/malformed policy) exits `2` **before** worktree creation and `handoff.md` lookup; `AI_WORKFLOW_POLICIES_DIR` is ignored; missing/malformed policy with `--tier` fails open with `WARN:`.
  - [ ] `bin/ai-delegate --help` updates `--tier` and documents exit `2` for retired models.
  - [ ] `tests/test_t2_ai_delegate.sh` replaces positive `gemini-4-argon-high` fixtures with `gemini-4-neon-high`; `tests/test_review_runner.sh` asserts `review challenge`/`review audit` resolve flagship models (`gemini-4-neon-high` / `opus --effort high`).
- **Verification Command:** `bash -n bin/ai-delegate && bash tests/test_t2_ai_delegate.sh && bash tests/test_review_runner.sh`
- **Status:** `[ ] pending`

### `T3`: Retire `Argon` & `3.8 Flash` in active skills, 16 prompt `model_targets`, `GLOSSARY.md`, and enable the `S23.3b` gate in `tests/validate_schemas.py`
- **Covers Spec IDs:** `S23.3a`, `S23.3b`
- **Dependencies:** `T1b`
- **Route:** `worker`
- **Risk Tier:** `medium`
- **Target Modules / Files:**
  - `plugins/sdlc-studio/skills/sdlc-model-router/SKILL.md`
  - `prompts/**/*.md` (16 `model_targets` frontmatter headers)
  - `GLOSSARY.md`
  - `CHANGELOG.md`
  - `tests/validate_schemas.py`
  - `tests/test_model_routing.sh`
- **Acceptance Criteria:**
  - [ ] `sdlc-model-router/SKILL.md` (`<= 35` lines), all 16 `prompts/**/*.md` `model_targets`, and `GLOSSARY.md` remove `Argon` and `3.8 Flash` without modifying any prompt version body (`## vN`) or `current` version.
  - [ ] `validate_no_retired_models(targets)` is implemented in `tests/validate_schemas.py` and wired into default, `--skills`, and `--prompts` modes, with isolated negative tests in `tests/test_model_routing.sh` covering `SKILL.md`, prompt file, `GLOSSARY.md`, and `GLOBAL_RULES.md`.
  - [ ] `CHANGELOG.md` records Spec 023 under `[Unreleased]`, and `python3 -B tests/validate_schemas.py` passes with zero retired-model hits and zero `>= 50`-char prose duplication.
- **Verification Command:** `python3 -B tests/validate_schemas.py && bash tests/test_model_routing.sh && bash tests/test_t1_prompts.sh`
- **Status:** `[ ] pending`

### `T4`: Implement enabled-plugin-aware `P-03`, `P-03-STALE`, and `P-06` checks in `bin/lib/doctor.py`
- **Covers Spec IDs:** `S23.4a`, `S23.4b`
- **Dependencies:** `T1a`
- **Route:** `worker`
- **Risk Tier:** `medium`
- **Target Modules / Files:**
  - `bin/lib/doctor.py`
  - `tests/test_doctor.sh`
- **Acceptance Criteria:**
  - [ ] RED tests in `tests/test_doctor.sh` verify: (a) enabled plugin `mcp_config.json` duplicating `mcp_config.json` triggers `P-03: WARN` (`exit 3`); (b) disabled plugin (`enabled: false` in `config.json`) duplicating `context7` OR stale `~/.gemini/antigravity/mcp/context7_context7` triggers `P-03-STALE: WARN` (`exit 3`); (c) 40 skills inside a disabled plugin do NOT trigger `P-06: WARN` (`exit 0`, `0` overlaps).
  - [ ] Minimal implementation in `bin/lib/doctor.py` passes all existing and new `tests/test_doctor.sh` cases in an isolated throwaway `HOME`.
- **Verification Command:** `TMP_H="$(mktemp -d)" && trap 'rm -rf "$TMP_H"' EXIT && HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null && HOME="$TMP_H" bash tests/test_doctor.sh`
- **Status:** `[ ] pending`

### `T5`: Add skill size caps and active MCP/skill footprint checks (`--strict-footprint`) to `tests/verify_budgets.py`
- **Covers Spec IDs:** `S23.5b`
- **Dependencies:** `T1b`, `T4`
- **Route:** `worker`
- **Risk Tier:** `medium`
- **Target Modules / Files:**
  - `tests/verify_budgets.py`
  - `tests/test_model_routing.sh`
- **Acceptance Criteria:**
  - [ ] RED tests verify: (a) skill exceeding `max_skill_lines` or `max_skill_bytes`, or total `sdlc-studio` skills exceeding `max_sdlc_skills_total_bytes`, exits `1`; (b) active unique MCP count boundary on one agent passes at `8` and fails at `9` (exit `1`); (c) soft breaches (`> max_global_skills_warn`, `> max_global_mcps_warn`, duplicate active MCPs) emit `WARN:` and exit `0` in default mode, and exit `1` with `--strict-footprint`; (d) disabled plugins in `~/.gemini/config/config.json` are excluded from active counts.
  - [ ] Minimal implementation in `tests/verify_budgets.py` passes GREEN and keeps `tests/test_doctor.sh` (`S2.3b`, `S2.3d`) passing (`exit 3`, `0 FAIL`).
- **Verification Command:** `TMP_H="$(mktemp -d)" && trap 'rm -rf "$TMP_H"' EXIT && HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null && HOME="$TMP_H" python3 -B tests/verify_budgets.py --strict-footprint && HOME="$TMP_H" bash tests/test_doctor.sh && bash tests/test_model_routing.sh`
- **Status:** `[ ] pending`

### `T6`: Worktree-safe pre-install full regression & live dry-run proof
- **Covers Spec IDs:** `S23.6a`
- **Dependencies:** `T1a`, `T1b`, `T2`, `T3`, `T4`, `T5`
- **Route:** `worker`
- **Risk Tier:** `medium`
- **Target Modules / Files:**
  - `specs/023-model-routing-and-footprint-hygiene/handoff.md`
- **Acceptance Criteria:**
  - [ ] Full worktree-safe regression (`bash -n`, `validate_schemas.py`, all offline `tests/test_*.sh`, throwaway-`HOME` `verify_budgets.py --strict-footprint` + `test_t4_skills.sh` + `test_doctor.sh`) passes `0` failures.
  - [ ] Live `--dry-run` proofs confirm `ai-delegate gemini --prompt-id reviewer/adversarial-diff-review --tier 3 --dry-run` selects `gemini-4-neon-high` and `ai-delegate claude ... --tier 3 --dry-run` selects `opus --effort high`.
  - [ ] Record concise verification summary in `handoff.md` (full log in `mktemp`). Commit final `tasks.md` before setting `Current Phase: Verify`.
- **Verification Command:** `bash -c 'set -euo pipefail; export PYTHONDONTWRITEBYTECODE=1 AI_WORKFLOW_TELEMETRY=off AI_WORKFLOW_ENGRAM=off; bash -n bin/ai-delegate bin/ai-workflow bin/project-bootstrap install.sh; python3 -B tests/validate_schemas.py; for t in tests/test_*.sh; do case "$t" in *test_t0_rdd_env.sh|*test_t4_skills.sh|*test_doctor.sh) continue;; esac; bash "$t"; done; TMP_H="$(mktemp -d)"; trap "rm -rf \"$TMP_H\"" EXIT; HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null; HOME="$TMP_H" python3 -B tests/verify_budgets.py --strict-footprint; HOME="$TMP_H" bash tests/test_t4_skills.sh; HOME="$TMP_H" bash tests/test_doctor.sh'`
- **Status:** `[ ] pending`

### `T7`: Live `$HOME` `context7` duplicate cleanup, merge, and full live regression
- **Covers Spec IDs:** `S23.4c`, `S23.6c`
- **Dependencies:** `T6` (and passing `Verify` audit)
- **Route:** `human-only`
- **Risk Tier:** `high (~/.gemini/config/**)`
- **Target Modules / Files:**
  - `~/.gemini/config/plugins/context7` (uninstall unused disabled plugin)
  - `~/.gemini/antigravity/mcp/context7_context7` (remove stale duplicate MCP cache)
- **Acceptance Criteria:**
  - [ ] Merge `feat/023-model-routing-and-footprint-hygiene` into `main` and run `ai-workflow sync-links`.
  - [ ] Run `agy plugin uninstall context7` (or remove `~/.gemini/config/plugins/context7`) and remove stale `~/.gemini/antigravity/mcp/context7_context7`.
  - [ ] Run unmodified `bash tests/run_all.sh` (exits `0`, `ALL SUITES PASSED`) and `ai-workflow doctor --global --json` (`P-03: PASS`, `P-03-STALE: PASS`, `BUDGETS: PASS`).
- **Verification Command:** `bash tests/run_all.sh && ai-workflow doctor --global --json | jq -e '(.checks[] | select(.id=="P-03") | .status) == "PASS" and (.checks[] | select(.id=="P-03-STALE") | .status) == "PASS" and (.checks[] | select(.id=="BUDGETS") | .status) == "PASS"'`
- **Status:** `[ ] pending`
