# Specification: `001-command-contract-and-spec-nfr`

- **Change ID:** `001-command-contract-and-spec-nfr`
- **Status:** `Approved` (by `fede`, `2026-11-27`)
- **Tier:** `Tier 3` (Touches High-Risk Surface `bin/ai-workflow` and `bin/project-bootstrap` in `~/.config/ai-workflow/AGENTS.md`; requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Surfaces:** `templates/**`, `templates-optional/**`, `bin/ai-workflow`, `bin/project-bootstrap`, `tests/test_t3_templates.sh`, `tests/validate_schemas.py`
- **IDs Covered:** `A-03`, `C-01`, `E-04` (partial)
- **Target Release:** `v2.6`
- **Related ADRs:** `docs/adr/0003-unified-command-contract-task-runner.md` (`Accepted`)

---

## 1. Problem & Objective

1. **Unstable command interface (`A-03`):** Bootstrapped projects currently use free-form `<command>` placeholders in `templates/AGENTS.md`. Agents, pre-commit hooks, `ai-workflow doctor`, and CI workflows cannot invoke a predictable interface across stacks.
2. **Missing NFRs & brownfield spec templates (`C-01`):** `templates/specs/_template/spec.md` only captures functional `Given/When/Then` criteria; non-functional quality attributes and non-feature workflows (refactors, audits, migrations, incidents/hotfixes, deprecations) have no standardized templates.

**Objective:** Establish a 10-verb Command Contract (`just` primary + `Makefile` fallback, per **OQ-4 Accepted**) using hyphenated recipe names valid in both `just` and GNU `make` (`test-diff`, `fmt-fix`), add mandatory measurable NFRs to `spec.md`, and add 5 brownfield spec variants under `templates-optional/spec-variants/` (kept outside `templates/` so `project-bootstrap` does not copy opt-in files automatically).

---

## 2. Scope & Out of Scope

- **In Scope:**
  - Standard 10-verb Command Contract (`setup`, `lint`, `fmt`, `test`, `test-diff`, `build`, `scan`, `e2e`, `release`, `doctor`, plus optional `fmt-fix`) in `templates/AGENTS.md`, `templates/justfile`, and `templates/Makefile`.
  - Fenced machine-readable High-Risk glob block (` ```globs `) in `templates/AGENTS.md` (consumed by `specs/003`).
  - Mandatory `## Non-Functional Requirements` section + `Surfaces:` header field in `templates/specs/_template/spec.md` (each NFR measurable or `N/A` with justification).
  - Five brownfield spec variants under `templates-optional/spec-variants/`: `refactor.md`, `audit.md`, `migration.md`, `incident-hotfix.md`, `deprecation.md`.
  - Extend `bin/ai-workflow new-spec <slug> [--type feature|refactor|audit|migration|incident|deprecation]`:
    - Explicit mapping: `incident` → `incident-hotfix.md`; all others → `<type>.md`.
    - Lookup order: project `specs/_variants/<file>` → global `~/.config/ai-workflow/templates-optional/spec-variants/<file>` (per-file fallback for v2.5 projects lacking `_variants/`).
    - Unified usage-error exit code **`2`** for both missing slug and invalid `--type`.
  - Extend `tests/test_t3_templates.sh` and `tests/validate_schemas.py`.
- **Out of Scope:**
  - Installing `just` or `mise` on the host machine.
  - Stack-specific command bodies (handled by packs in `specs/007`).

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

| Component | Change | Antigravity & Claude Code Behavior |
| :--- | :--- | :--- |
| `templates/AGENTS.md` | 10-verb Command Contract table + fenced `globs` block under `## High-Risk Surfaces`. | Read identically by both agents. |
| `templates/justfile` & `templates/Makefile` | Stubbed 10-verb recipes using valid hyphenated names (`test-diff`, `fmt-fix`) that exit `1` with an explicit `TODO: configure <verb>` message until implemented. | Identical CLI execution (`just <verb>` / `make <verb>`). |
| `templates/specs/_template/spec.md` | Add `Surfaces:` header + `## Non-Functional Requirements` 7-axis table. | Scaffolded by `ai-workflow new-spec`. |
| `templates-optional/spec-variants/*.md` | 5 concise variants (`<= 60` lines each), NOT copied by `project-bootstrap` by default. | Resolved on demand by `ai-workflow new-spec --type`. |

**Proposed `GLOSSARY.md` additions:** `Command Contract`, `Brownfield Spec Variant`, `NFR Gate`.

---

## 4. Acceptance Criteria (Falsifiable)

- **`S1.1` (Command Contract Templates & Failing Stubs):**
  - **Given:** A freshly bootstrapped directory created via `project-bootstrap <tmp_dir>`.
  - **When:** Inspecting `<tmp_dir>/AGENTS.md`, `<tmp_dir>/justfile`, `<tmp_dir>/Makefile`, and running `make -C <tmp_dir> doctor`.
  - **Then:** All 10 verbs (`setup`, `lint`, `fmt`, `test`, `test-diff`, `build`, `scan`, `e2e`, `release`, `doctor`) appear in `AGENTS.md`, `justfile`, and `Makefile`; zero colon-containing recipe names exist in `justfile`; `make -C <tmp_dir> doctor` exits non-zero (`2`) and prints `TODO:` to stderr/stdout; `templates-optional/` files are NOT copied into `<tmp_dir>`.
- **`S1.2` (Mandatory NFR Section & Surfaces Header):**
  - **Given:** `ai-workflow new-spec sample-feat` run in `<tmp_dir>`.
  - **When:** Inspecting `<tmp_dir>/specs/sample-feat/spec.md`.
  - **Then:** Exit code is `0`; contains `Surfaces:`, `Status: Draft`, and `## Non-Functional Requirements` with all 7 required axes (Performance, Security, Accessibility, Privacy/PII, Availability, Cost, Compatibility).
- **`S1.3` (Brownfield Spec Variants, Lookup Fallback & Unified Exit Code `2`):**
  - **Given:** A v2.5 temp repo without `specs/_variants/`.
  - **When:** Running `ai-workflow new-spec legacy-clean --type refactor` and `--type incident` (plus `audit`, `migration`, `deprecation`), and also running `ai-workflow new-spec` (missing slug) and `ai-workflow new-spec bad --type foo`.
  - **Then:** Valid variants exit `0` and generated `spec.md` is byte-identical to the corresponding `templates-optional/spec-variants/<mapped>.md` after `<change-slug>`/`<date>` placeholder substitution (`incident` maps to `incident-hotfix.md`); both missing slug and invalid `--type` exit **`2`** (`USAGE_ERROR`).
- **`S1.4` (Non-Destructive Guarantee):**
  - **Given:** An existing project with custom `Makefile` and `AGENTS.md`.
  - **When:** `project-bootstrap <existing_dir>` runs.
  - **Then:** Existing `Makefile` and `AGENTS.md` are byte-identical before and after (`[SKIP]`).

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** (hard rule) in `GLOBAL_RULES.md`, `rules/GEMINI.md`, and `rules/claude-workflow-block.md`.
- **Performance:** `ai-workflow new-spec` executes in `< 200ms`.
- **Compatibility:** 100% backward compatible with `ai-workflow new-spec <slug>` and existing v2.5 projects.

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: shared-contracts (changing new-spec exit code for missing slug from 1 to 2 and updating AGENTS.md template)`. Verified across `tests/run_all.sh`.
- **Rollback:** Revert the Conventional Commit per slice; zero `$HOME` state mutated.
- **Tests to add (`tests/`):**
  - Extend `tests/test_t3_templates.sh` (already registered in `tests/run_all.sh`) for `S1.1`–`S1.4`.
  - Extend `tests/validate_schemas.py` to validate `templates-optional/spec-variants/*.md` and zero duplication vs `GLOBAL_RULES.md`.

---

## 7. Resolved Decisions

- **OQ-4 (Resolved 2026-11-27 by `fede`):** `just` primary + `Makefile` zero-dependency fallback; hyphenated verb names (`test-diff`, `fmt-fix`).
