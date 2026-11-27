# Specification: `005-testing-threat-modeling-and-evals`

- **Change ID:** `005-testing-threat-modeling-and-evals`
- **Status:** `Approved` (by `fede`, `2026-11-27`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces `bin/ai-workflow` and `plugins/sdlc-studio/plugin.json` in `~/.config/ai-workflow/AGENTS.md`; requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Surfaces:** `bin/ai-workflow`, `bin/lib/prompt_eval.py`, `prompts/architect/threat-model-stride.md`, `prompts/README.md`, `templates-optional/architect/**`, `plugins/sdlc-studio/plugin.json`, `plugins/sdlc-studio/skills/sdlc-testing-strategy/SKILL.md`, `evals/prompts/**`, `GLOSSARY.md`, `tests/validate_schemas.py`, `tests/test_t3_templates.sh`, `tests/test_t4_skills.sh`, `tests/test_prompt_evals.sh`, `tests/run_all.sh`
- **IDs Covered:** `C-04`, `B-04`, `B-02`, `E-01`, `E-04` (partial)
- **Target Release:** `v2.7`
- **Related ADRs:** `docs/adr/0003-unified-command-contract-task-runner.md` (`Accepted`)

---

## 1. Problem & Objective

1. **AI-written tests can be tautological (`C-04`, `B-04`):** TDD + E2E alone do not prove that tests actually catch regressions. Diff-scoped mutation testing, diff coverage, property-based testing, contract testing, and flaky-test quarantine are missing.
2. **Architect role lacks threat modeling & continuous architecture verification (`B-02`):** Tier 3 specs lack mandatory STRIDE threat modeling, C4-as-code diagrams, and automated architectural fitness functions.
3. **Prompt Retro lacks objective evals (`E-01`):** `sdlc-release-and-observability`'s 2-strike rollback relies on manual metrics with zero golden-set eval fixtures across the 8 existing versioned prompts.

**Objective:** Add (a) an advanced testing strategy skill (`test-diff` contract with diff coverage `>= 80%` and diff mutation testing `>= 70%` advisory per **OQ-8 Accepted** + flaky quarantine policy), (b) STRIDE threat modeling + C4 + architecture fitness templates under `templates-optional/architect/` for Tier 3, and (c) a local Golden-Set Prompt Eval harness (`ai-workflow prompts eval`) integrated with `ai-workflow prompts review` via `versions[].metric_delta`.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **Testing Strategy (`C-04`, `B-04`):**
    - On-demand skill `plugins/sdlc-studio/skills/sdlc-testing-strategy/SKILL.md` (`<= 40` lines, zero prose duplication vs `GLOBAL_RULES.md`) defining the test pyramid/trophy per pack, `test-diff` thresholds (**OQ-8 Accepted**: diff line coverage `>= 80%`, diff mutation score `>= 70%` advisory in `v2.7` / blocking in `v3.0`), diff-scoped mutation tools (`Stryker` TS, `mutmut` Python, `gremlins` Go, `PIT` Java), property-based testing (`Hypothesis`, `fast-check`), API contract testing (`Pact`, `Schemathesis`), synthetic test data policy (zero prod PII), and flaky-test quarantine (`@quarantine(ticket, expires_on)`).
    - Register `"skills/sdlc-testing-strategy"` in `plugins/sdlc-studio/plugin.json` (bump version `2.5.0` → `2.7.0`) and add `sdlc-testing-strategy` to `REQUIRED_SKILLS`, `<= 40`-line budget check, and `AI_WORKFLOW_PLUGIN_DIR` / `--plugin-dir` override in `tests/validate_schemas.py`.
  - **Expanded Architect Role (`B-02`):**
    - Read-only prompt `prompts/architect/threat-model-stride.md` (`v1`, `<= 60` lines, valid frontmatter, enforced `plan` mode by `ai-delegate`).
    - Optional templates under `templates-optional/architect/` (kept outside `templates/` so greenfield repos are not cluttered):
      - `templates-optional/architect/threat-model-stride.md` (all 6 full STRIDE headings: `Spoofing`, `Tampering`, `Repudiation`, `Information Disclosure`, `Denial of Service`, `Elevation of Privilege` + `Mitigation Status` column).
      - `templates-optional/architect/architecture-c4.md` (C4-as-code Mermaid Context/Container/Component templates + fitness-function examples: `import-linter`, `dependency-cruiser`, `ArchUnit`).
  - **Prompt Golden-Set Evals (`E-01`):**
    - `evals/prompts/<role>/<task>.jsonl` with `>= 5` deterministic golden cases each for `reviewer/adversarial-diff-review`, `reviewer/security-audit`, and `architect/spec-challenge`. Each JSONL object requires: `id`, `input`, `expected_findings[]`, `must_not_miss[]`.
    - `bin/lib/prompt_eval.py` (stdlib-only + PyYAML, run via `python3 -B`) wired into `ai-workflow prompts eval <role/task> [--dry-run] [--runner-cmd <cmd>] [--record]`:
      - Strict prompt ID validation: `^[a-z0-9_-]+/[a-z0-9_-]+$` (blocks `../` path traversal).
      - `--dry-run`: validates JSONL schema and prompt existence with **zero** external CLI/API calls.
      - `--runner-cmd <cmd>` (for deterministic testing/mocking) or `ai-delegate` (live):
        - **Runner I/O contract:** for each golden case, `prompt_eval.py` pipes the case's `input` string (UTF-8) to the runner's stdin and captures stdout as findings text.
        - **Pass/fail rule:** a case passes iff every entry in `expected_findings[]` appears in stdout (case-insensitive substring match). If any entry in `must_not_miss[]` is absent from stdout, `must_not_miss_failed = true` (always triggers `REGRESSION_DETECTED`, exit `8`).
      - **Result storage & 2-strike integration:** `--record` is the ONLY mode that mutates prompt frontmatter; it writes `metric_delta: "eval=<passed>/<total>"` strictly to the `current` version entry, and ONLY when that entry has `status: pending_review` (otherwise exits `9` `VERSION_STATE_INVALID`, matching `prompts review`). This keeps 100% of Prompt Retro writes strictly inside `prompts/**` (preserving `prompts check-boundary` and `AGENTS.md`).
      - **Regression rule:** If `must_not_miss_failed` is true OR the evaluated `passed/total` ratio is strictly lower than the latest `accepted` version's `eval=<p>/<t>` ratio in frontmatter, `prompts eval` prints `REGRESSION_DETECTED` and exits `8` (after recording `metric_delta` if `--record` was passed). `ai-workflow prompts review` (list mode) inspects `metric_delta` and flags regressed `pending_review` versions with `[REGRESSION_DETECTED — recommend --reject (2-strike)]`.
  - Add glossary terms to `GLOSSARY.md`: `Diff Mutation Score`, `STRIDE Threat Model`, `Architecture Fitness Function`, `Prompt Golden Set`.
- **Out of Scope:**
  - Running live paid LLM API calls or requiring `just`/`stryker`/`mutmut`/`gremlins`/`go-mutesting` inside `tests/run_all.sh` (none of those mutation CLIs are installed on this host; all tests run deterministically offline).

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- **Dual-Agent Parity:** Both Antigravity and Claude Code load `sdlc-testing-strategy` on demand (registered in `plugin.json` and symlinked via `sync-links`), invoke `architect/threat-model-stride` in read-only `plan` mode, and execute `ai-workflow prompts eval` via CLI.
- **CLI Exit Codes (`ai-workflow prompts eval`):**

| Exit Code | Token | Trigger |
| :---: | :--- | :--- |
| `0` | — | `--dry-run` schema valid, or eval run passed without regression |
| `2` | `USAGE_ERROR` | Missing `<role/task>` or unknown flag |
| `3` | `PROMPT_NOT_FOUND` | Invalid `<role/task>` regex (including `../`), missing prompt `.md`, or missing `evals/prompts/<role>/<task>.jsonl` |
| `4` | `EVAL_SCHEMA_ERROR` | Malformed JSONL line or missing required keys (`id`, `input`, `expected_findings`, `must_not_miss`) |
| `5` | `RUNNER_UNAVAILABLE` | Live eval invoked without `--dry-run` and without `--runner-cmd` when `ai-delegate` is unavailable |
| `8` | `REGRESSION_DETECTED` | Eval score regressed vs latest `accepted` version or a `must_not_miss` assertion failed |
| `9` | `VERSION_STATE_INVALID` | `--record` invoked when `current` version is not `pending_review` |

---

## 4. Acceptance Criteria (Falsifiable)

- **`S5.1` (STRIDE & C4 Templates — Positive + Negative Verification):**
  - **Given:** `prompts/architect/threat-model-stride.md`, `templates-optional/architect/threat-model-stride.md`, and `templates-optional/architect/architecture-c4.md`.
  - **When:** `python3 tests/validate_schemas.py` and `bash tests/test_t3_templates.sh` run.
  - **Then:** Both exit `0`; `test_t3_templates.sh` asserts all 6 exact STRIDE headings (`Spoofing`, `Tampering`, `Repudiation`, `Information Disclosure`, `Denial of Service`, `Elevation of Privilege`) + `Mitigation Status` column, AND includes a negative test proving a template missing any category causes the validator to fail (non-zero).
- **`S5.2` (Prompt Golden-Set Schema, Path-Traversal Guard & Zero-API `--dry-run`):**
  - **Given:** Golden-set fixtures under `evals/prompts/` (`>= 5` cases each for `reviewer/adversarial-diff-review`, `reviewer/security-audit`, and `architect/spec-challenge`), plus stub `claude`/`gemini`/`agy` binaries on `PATH` that exit `99` if called.
  - **When:** `ai-workflow prompts eval reviewer/adversarial-diff-review --dry-run` and `ai-workflow prompts eval ../etc/passwd --dry-run` run.
  - **Then:** Valid ID exits `0` in `< 500ms` without invoking any stub binary; `../etc/passwd` exits `3` (`PROMPT_NOT_FOUND`); malformed JSONL fixture exits `4` (`EVAL_SCHEMA_ERROR`).
- **`S5.3` (Mock Eval Scoring & 2-Strike Review Integration):**
  - **Given:** A temp copy of a prompt with `v1` (`accepted`, `metric_delta: "eval=5/5"`) and `v2` (`pending_review`), evaluated via `--runner-cmd` mock returning `3/5` (and `--record`).
  - **When:** `bash tests/test_prompt_evals.sh` runs `ai-workflow prompts eval` followed by `ai-workflow prompts review`.
  - **Then:** `prompts eval` exits `8` with `REGRESSION_DETECTED`, records `eval=3/5` in `v2`'s `metric_delta`, and `prompts review` prints `[REGRESSION_DETECTED — recommend --reject (2-strike)]` for `v2`.
- **`S5.4` (Skill Registration, Budget `<= 40` Lines & Zero Duplication):**
  - **Given:** `plugins/sdlc-studio/skills/sdlc-testing-strategy/SKILL.md` and `plugins/sdlc-studio/plugin.json`.
  - **When:** `python3 tests/validate_schemas.py`, `python3 tests/verify_budgets.py`, and `bash tests/test_t4_skills.sh` run.
  - **Then:** All exit `0`; `validate_schemas.py` explicitly enforces `sdlc-testing-strategy` in `REQUIRED_SKILLS`, `<= 40` lines limit (verified via negative test using `AI_WORKFLOW_PLUGIN_DIR` temp copy with a `41`-line skill), `plugin.json` registration, and zero `>= 50`-char prose duplication vs `GLOBAL_RULES.md`.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules; `+1` on-demand skill (`<= 40` lines) in `sdlc-studio`.
- **Performance:** `ai-workflow prompts eval --dry-run` completes in `< 500ms` (verified via timed assertion in `tests/test_prompt_evals.sh`).
- **Offline Determinism:** `tests/run_all.sh` requires zero external API keys and zero optional mutation binaries (`stryker`, `mutmut`, `gremlins`, `just`).

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: shared-contracts (updating plugin.json, REQUIRED_SKILLS, and bin/ai-workflow prompts subcommand)`. Mitigated by full regression run of `tests/run_all.sh` + `sync-links --dry-run`.
- **Rollback:** Revert skill, manifest, prompt, eval fixtures, and CLI commits; existing 8 prompts and `prompts review` remain backward-compatible.
- **Tests to add/update (`tests/`):**
  - `tests/test_prompt_evals.sh`: validates `S5.2` (including `../` traversal, malformed JSONL, stubbed `PATH` zero-API check, `< 500ms` timing) and `S5.3` (mock runner `3/5` vs `5/5`, exit `8`, `prompts review` 2-strike output).
  - `tests/test_t3_templates.sh`: positive + negative STRIDE & C4 template checks (`S5.1`).
  - `tests/validate_schemas.py` & `tests/test_t4_skills.sh`: `sdlc-testing-strategy` in `REQUIRED_SKILLS`, `<= 40` line limit + negative test, `evals/prompts/**/*.jsonl` schema check (`S5.4`).
  - `tests/run_all.sh`: registers `tests/test_prompt_evals.sh`.

---

## 7. Open Questions

- None blocking (**OQ-8** resolved `2026-11-27`: diff mutation score `>= 70%` advisory in `v2.7` / blocking in `v3.0`, diff line coverage `>= 80%`).
