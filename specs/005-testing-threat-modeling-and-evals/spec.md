# Specification: `005-testing-threat-modeling-and-evals`

- **Change ID:** `005-testing-threat-modeling-and-evals`
- **Status:** `Draft`
- **Tier:** `Tier 2` (New on-demand testing/threat-modeling skills, prompts, templates, and prompt eval harness; zero High-Risk Surfaces mutated)
- **IDs Covered:** `C-04`, `B-04`, `B-02`, `E-01`, `E-04` (partial)
- **Target Release:** `v2.7`
- **Related ADRs:** `docs/adr/0003-unified-command-contract-task-runner.md`

---

## 1. Problem & Objective

1. **AI-written tests can be tautological (`C-04`, `B-04`):** TDD + E2E alone do not prove that tests actually catch regressions. Diff-scoped mutation testing, diff coverage, property-based testing, contract testing, and flaky-test quarantine are missing.
2. **Architect role lacks threat modeling & continuous architecture verification (`B-02`):** Tier 3 specs lack mandatory STRIDE threat modeling, C4-as-code diagrams, and automated architectural fitness functions.
3. **Prompt Retro lacks objective evals (`E-01`):** `sdlc-release-and-observability`'s 2-strike rollback relies on manual metrics with zero golden-set eval fixtures for any of the 7 versioned prompts.

**Objective:** Add (a) an advanced testing strategy (`test:diff` contract with diff coverage & diff mutation testing + flaky quarantine policy), (b) STRIDE threat modeling + C4 + architecture fitness templates for Tier 3, and (c) a local Golden-Set Prompt Eval harness integrated with `ai-workflow prompts review`.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **Testing Strategy (`C-04`, `B-04`):**
    - On-demand skill `plugins/sdlc-studio/skills/sdlc-testing-strategy/SKILL.md` defining the test pyramid/trophy per pack, diff-coverage gate (`>= 80%` default, configurable via OQ-8), diff-scoped mutation testing (`Stryker` for TS, `mutmut` for Python, `go-mutesting` / `gremlins` for Go, `PIT` for Java), property-based testing (`Hypothesis`, `fast-check`), API contract testing (`Pact` / `Schemathesis`), synthetic test data policy (fixtures/factories, zero prod PII), and flaky-test quarantine (`@quarantine(ticket, expires_on)`).
  - **Expanded Architect Role (`B-02`):**
    - New read-only prompt `prompts/architect/threat-model-stride.md` (`v1`, `<= 60` lines) + template `templates/docs/threat-model-stride.md` (mandatory for Tier 3 specs).
    - C4-as-code Mermaid templates (`templates/docs/architecture-c4.md`) + fitness-function examples (`import-linter`, `dependency-cruiser`, `ArchUnit`).
  - **Prompt Golden-Set Evals (`E-01`):**
    - `evals/prompts/<role>/<task>.jsonl` with 5–10 deterministic golden test cases per core prompt (e.g., diff with known SQLi/logic bug for `reviewer/adversarial-diff-review`, ambiguous spec for `architect/spec-challenge`).
    - CLI command `ai-workflow prompts eval <role/task> [--dry-run]` reporting pass/fail score and feeding `ai-workflow prompts review` + Prompt Retro 2-strike rollback.
- **Out of Scope:**
  - Running live paid LLM API calls inside `tests/run_all.sh` (unit tests validate eval schema & mock runner; live evals are invoked explicitly by the user or `prompts eval`).

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- **Dual-Agent Parity:** Both Antigravity and Claude Code load `sdlc-testing-strategy` on demand (symlinked via `sync-links`), invoke `architect/threat-model-stride` in read-only `plan` mode for Tier 3 specs, and execute `ai-workflow prompts eval` via CLI (which can target either `claude` or `agy` via `ai-delegate`).
- **Context Footprint:** `sdlc-testing-strategy` is a single concise skill (`<= 40` lines); all detailed per-language recipes live in pack templates (`007`) and `references/`.

**Proposed `GLOSSARY.md` additions:** `Diff Mutation Score`, `STRIDE Threat Model`, `Architecture Fitness Function`, `Prompt Golden Set`.

---

## 4. Acceptance Criteria (Falsifiable)

- **`S5.1` (Threat Model & C4 Templates):**
  - **Given:** `prompts/architect/threat-model-stride.md`, `templates/docs/threat-model-stride.md`, and `templates/docs/architecture-c4.md`.
  - **When:** `python3 tests/validate_schemas.py` runs.
  - **Then:** Exits `0`; STRIDE template covers all 6 categories (Spoofing, Tampering, Repudiation, Information Disclosure, DoS, Elevation of Privilege) with mitigation status.
- **`S5.2` (Prompt Golden-Set Schema & Dry-Run Eval):**
  - **Given:** Golden-set fixtures under `evals/prompts/` (at least 5 cases each for `reviewer/adversarial-diff-review`, `reviewer/security-audit`, and `architect/spec-challenge`).
  - **When:** `ai-workflow prompts eval reviewer/adversarial-diff-review --dry-run` runs.
  - **Then:** Exits `0`, validates all JSONL cases (input, expected findings, must-not-miss assertions), and prints summary without calling external APIs.
- **`S5.3` (Mock Eval Scoring & 2-Strike Integration):**
  - **Given:** A mock eval runner returning 3/5 vs 5/5 on two consecutive versions `v1` and `v2`.
  - **When:** `tests/test_prompt_evals.sh` runs.
  - **Then:** Regression is flagged (`REGRESSION_DETECTED`) and triggers the 2-strike rollback recommendation in `prompts review`.
- **`S5.4` (Zero Duplication & Skill Budget):**
  - **Given:** `plugins/sdlc-studio/skills/sdlc-testing-strategy/SKILL.md`.
  - **When:** `python3 tests/validate_schemas.py` and `python3 tests/verify_budgets.py` run.
  - **Then:** Both exit `0` with zero `>= 50`-char prose duplication vs `GLOBAL_RULES.md`.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules; `+1` on-demand skill in `sdlc-studio`.
- **Performance:** `ai-workflow prompts eval --dry-run` completes in `< 500ms`; diff-scoped mutation testing targets changed lines only (avoiding full-repo mutation timeouts).
- **Tooling Verification Note (Rule 4):** `go-mutesting` maintenance status varies across forks (e.g., `gremlins` is actively maintained in Go) — verify exact active Go mutation tool before implementing `lang-go` pack.

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: untested-paths (if mutation testing is too slow locally, developers skip it)`. Mitigated by strictly diff-scoped mutation runs in `test:diff` / CI.
- **Rollback:** Revert skill, prompt, and eval harness commits; existing 7 prompts and `prompts review` remain backward-compatible.
- **Tests to add (`tests/`):**
  - `tests/test_prompt_evals.sh`: validates JSONL schemas, `--dry-run`, and mock regression detection (`S5.2`–`S5.3`).
  - Update `tests/validate_schemas.py` to validate `evals/prompts/**/*.jsonl` and the new prompt/skill.

---

## 7. Open Questions

- **OQ-8:** Minimum diff mutation score (recommended: `>= 70%`) and minimum diff line coverage (recommended: `>= 80%`) — tracked in `docs/roadmap/open-questions.md`.
