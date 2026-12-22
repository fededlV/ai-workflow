# Specification: `029-model-ladder-realignment`

- **Change ID:** `029-model-ladder-realignment`
- **Tier:** `Tier 3 (Critical — High-Risk Surfaces: policies/model-routing.json, GLOBAL_RULES.md)`
- **Surfaces:** `policies/model-routing.json, GLOBAL_RULES.md, GLOSSARY.md, plugins/sdlc-studio/skills/sdlc-model-router/SKILL.md, prompts/**/*.md, tests/test_model_routing.sh, tests/test_t2_ai_delegate.sh, tests/test_review_runner.sh`
- **Product Brief:** `N/A`
- **Status:** `Approved`
- **Approved By:** `fede`
- **Approval Date:** `2026-12-22`
- **Review Gate:** `auto`
- **Baseline Commit:** `53954d8`
- **Created:** `2026-12-22`

---

## 1. Objective

Realign the Asymmetric Model Ladder across Antigravity (Google AI Pro) and Claude Code (Claude Pro) to fix the inverted Carbon/Neon assignment, adopt newly released models (`Gemini Helium`, `Claude Haiku 5.5`, `Claude Sonnet 5.6`, `Claude Opus 5.6`), and configure `opus` (`effort: medium`) as the Tier 3 Claude Code builder while preserving strict schema, budget, and cross-vendor review contracts.

## 2. Assumptions & Preconditions

- `A1`: `agy models` on the host Google AI Pro account exposes `gemini-helium-{low,medium,high,xhigh}`, `gemini-4-neon-{low,medium,high,xhigh}`, `gemini-4-carbon-{low,medium,high}`, `gemini-4-hydrogen-{low,medium,high,xhigh}`, `gemini-pro-orchestrator` (Carbon), and `gemini-pro-orchestrator-neon` (Neon). `gemini-4-carbon` has no `xhigh` tier.
- `A2`: `claude` CLI (`2.1.355`) supports floating aliases `haiku` (`claude-haiku-5-5` with `--effort`), `sonnet` (`claude-sonnet-5-6`), and `opus` (`claude-opus-5-6`).
- `A3`: `Gemini 4 Carbon` is the deeper, higher-cost frontier reasoning model (appropriate for Verifier and Tier 3 Orchestrator), `Gemini 4 Neon` is the coding-agent workhorse (appropriate for Tier 2/3 Builder and Tier 2 Orchestrator), and `Gemini Helium` is the high-efficiency executor succeeding `Gemini 4 Hydrogen` (appropriate for Tier 1).
- `A4`: `Gemini 4 Hydrogen` remains available as a non-retired fallback in `agents.gemini.known_models`. `bin/ai-delegate` reads `policies/model-routing.json` dynamically without needing code edits.

## 3. Acceptance Criteria (Deterministic & Falsifiable)

### `S29.1`: Realigned `policies/model-routing.json` Catalog & Routes
- **`S29.1a`:**
  - **Given:** `policies/model-routing.json` with `schema_version: 1`.
  - **When:** `python3 tests/validate_schemas.py --policies` runs.
  - **Then:** It exits `0`; `agents.gemini.known_models` includes `gemini-helium-{low,medium,high,xhigh}` alongside existing `gemini-4-hydrogen-*`, `gemini-4-neon-*`, `gemini-4-carbon-*`, and orchestrator IDs; `agents.claude.known_models` includes `haiku`, `claude-haiku-5-5`, `claude-sonnet-5-6`, and `claude-opus-5-6` alongside existing entries; and `routes` maps:
    - Tier 1: `builder` (`gemini-helium-low` / `haiku` `low`), `verifier` (`gemini-helium-medium` / `haiku` `medium`), `orchestrator` (`gemini-helium-low` / `haiku` `low`).
    - Tier 2: `builder` (`gemini-4-neon-medium` / `sonnet` `medium`), `verifier` (`gemini-4-carbon-high` / `opus` `high`), `orchestrator` (`gemini-pro-orchestrator-neon` / `sonnet` `medium`).
    - Tier 3: `builder` (`gemini-4-neon-high` / `opus` `medium`), `verifier` (`gemini-4-carbon-high` / `opus` `high`), `orchestrator` (`gemini-pro-orchestrator` / `opus` `medium`).

### `S29.2`: Deterministic `ai-delegate` & `review_runner` Routing Behavior
- **`S29.2a`:**
  - **Given:** The updated `policies/model-routing.json`.
  - **When:** `bin/ai-delegate <agent> --prompt-id <id> --tier <1|2|3> --dry-run "Probe"` runs across all 12 `(agent, role_class, tier)` pairs (`gemini` and `claude` × `builder` and `verifier` × Tiers `1`, `2`, `3`).
  - **Then:** Each invocation exits `0` and emits the exact `--model` (and `--effort` for `claude`, no `--effort` for `gemini`) defined in `S29.1a`.
- **`S29.2b`:**
  - **Given:** `gemini` Tier 3 verifier resolves to `gemini-4-carbon-high` (which has `low`, `medium`, `high`, no `xhigh` or `max`).
  - **When:** `bin/ai-delegate gemini --prompt-id reviewer/adversarial-diff-review --tier 3 --effort low --dry-run "Probe"` runs, and when `--effort xhigh` or `--effort max` runs on the same route.
  - **Then:** `--effort low` exits `0` with `--model gemini-4-carbon-low` (no `--effort`); both `--effort xhigh` and `--effort max` exit `2` with `DELEGATE_ERROR: unsupported effort '<e>' for policy Gemini model 'gemini-4-carbon-high'` on stderr.
- **`S29.2c`:**
  - **Given:** `tests/test_review_runner.sh` executing mock `challenge` and `audit` runs with `gemini` as reviewer.
  - **When:** `bash tests/test_review_runner.sh` runs.
  - **Then:** Both challenge and audit delegate with `--model gemini-4-carbon-high` (no `--effort`), record `gemini-4-carbon-high` in `handoff.md`, and the suite exits `0`.

### `S29.3`: Synchronized Documentation, Skill & Prompt Metadata
- **`S29.3a`:**
  - **Given:** `plugins/sdlc-studio/skills/sdlc-model-router/SKILL.md`, `GLOBAL_RULES.md`, and `GLOSSARY.md`.
  - **When:** `python3 tests/validate_schemas.py` and `python3 tests/verify_budgets.py` run.
  - **Then:** Both exit `0`; `sdlc-model-router/SKILL.md` matches the `S29.1a` ladder and stays `<= 35` lines; `GLOBAL_RULES.md` references `Claude 5.6 / Haiku 5.5` and stays within byte/line budgets with zero prose duplication; `GLOSSARY.md` reflects `Gemini 4 Carbon` / `Claude Opus 5.6` as Superior Verifier and `Gemini 4 Neon`/`Carbon`/`Helium` + `Claude Sonnet 5.6`/`Opus 5.6` as Director models.
- **`S29.3b`:**
  - **Given:** All prompt files under `prompts/**/*.md`.
  - **When:** `python3 tests/validate_schemas.py --prompts` and `bash tests/test_model_routing.sh` run.
  - **Then:** Both exit `0`; all 15 verifier/architect/product/ux prompts list `[opus, gemini-4-carbon-high]` (zero `claude-opus-5.5` or `gemini-4-neon-high` in verifier `model_targets`); `prompts/builder/hotfix-tier1.md` lists `[haiku, gemini-helium-low]`; `prompts/builder/tdd-slice.md` lists `[sonnet, opus, gemini-4-neon-medium, gemini-4-neon-high]`; `prompts/qa/browser-e2e.md` lists `[haiku, sonnet, gemini-helium-low, gemini-4-neon-medium]`.

### `S29.4`: Full Verification Suite Regression Gate
- **`S29.4a`:**
  - **Given:** All changes from `S29.1`–`S29.3` applied.
  - **When:** `bash tests/run_all.sh`, `python3 tests/validate_schemas.py`, and `python3 tests/verify_budgets.py` run.
  - **Then:** Every command exits `0` with zero failures.

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | `N/A`: Policy JSON lookup and dry-run routing add zero runtime overhead (`< 5ms` delta). |
| **Security** | Preserves `ai-delegate` policy isolation (ignores `AI_WORKFLOW_POLICIES_DIR` at runtime) and fail-closed retired-model rejection (`exit 2`). |
| **Accessibility** | `N/A`: CLI/policy/documentation repository with no UI surfaces. |
| **Privacy/PII** | `N/A`: No PII stored or transmitted. |
| **Availability** | Keeps `gemini-4-hydrogen-*` and `claude-*-5-5` in `known_models` for explicit `--model` fallback without breaking legacy invocations. |
| **Cost** | Reduces Tier 1 token spend (`Helium` uses `>40%` fewer output tokens than `Hydrogen`; `Haiku 5.5` protects Claude Pro quota) and avoids spending `Carbon` on Tier 2/3 builder edits while concentrating `Carbon` / `Opus` on high-leverage verification and Tier 3 build. |
| **Compatibility** | `schema_version: 1` unchanged; existing explicit `--model` overrides for `gemini-4-hydrogen-*`, `claude-sonnet-5-5`, and `claude-opus-5-5` remain accepted. |

## 5. Risks, Edge Cases & Failure Modes

- **Risk 1 (Unsupported `xhigh` on Carbon):** Callers passing `--tier 3 --effort xhigh` to a `gemini` verifier will now fail fast with `exit 2` because `gemini-4-carbon-xhigh` does not exist. *Mitigation:* Explicitly covered in `S29.2b` and documented in `sdlc-model-router/SKILL.md`.
- **Risk 2 (Skill line-cap breach):** Expanding `sdlc-model-router/SKILL.md` past `35` lines fails `validate_schemas.py --skills`. *Mitigation:* Keep the table compact (`<= 35` lines) and verify in `S29.3a`.
- **Risk 3 (Test fixture drift):** `tests/test_model_routing.sh` mutates `spec-challenge.md` by string-replacing its Gemini target. *Mitigation:* Update the fixture string alongside prompt metadata in the same slice (`T2`).

## 6. Boundaries & Out of Scope

- **In Scope:** `policies/model-routing.json`, `GLOBAL_RULES.md`, `GLOSSARY.md`, `plugins/sdlc-studio/skills/sdlc-model-router/SKILL.md`, `model_targets` frontmatter in `prompts/**/*.md`, and test updates in `tests/test_model_routing.sh`, `tests/test_t2_ai_delegate.sh`, and `tests/test_review_runner.sh`.
- **Out of Scope:** Modifying `bin/ai-delegate` logic, retiring `gemini-4-hydrogen-*` or `claude-*-5-5`, changing `policies/context-budgets.json`, or altering prompt body instructions (`## vN` sections).
