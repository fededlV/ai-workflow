# Specification: `007-packs-and-profiles`

- **Change ID:** `007-packs-and-profiles`
- **Status:** `Draft`
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `bin/ai-workflow`, `bin/project-bootstrap`, plugin/skill discovery, and project upgrade lifecycle)
- **IDs Covered:** `A-02`, `A-06`, `E-04` (partial)
- **Target Release:** `v3.0`
- **Related ADRs:** `docs/adr/0002-pack-and-profile-architecture.md`

---

## 1. Problem & Objective

1. **Monolithic templates & context bloat (`A-02`):** Adding language- and domain-specific rules, CI jobs, and skills globally breaks the `<= 10,000`-byte global budget and loads irrelevant guidance into every project.
2. **No safe upgrade path (`A-06`):** Projects bootstrapped under v2.5 have no recorded workflow version, no `CHANGELOG.md` in `ai-workflow`, and no non-destructive `ai-workflow upgrade --dry-run` command to adopt v2.6/v3.0 changes safely.

**Objective:** Implement a modular pack/profile system (`core` + optional domain packs `web`, `api`, `mobile`, `infra`, `data`, `ai-app` + language packs `lang-python`, `lang-ts`, `lang-go`, `lang-java`) declared per project in `.ai-workflow.yml`, plus SemVer-tracked `ai-workflow upgrade --dry-run`.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - Pack directory layout `~/.config/ai-workflow/packs/<name>/pack.json` + `packs/_shared/` (zero-duplication shared snippets).
  - Project manifest `.ai-workflow.yml` (`workflow_version`, `entry_mode`, `packs[]`, `task_runner`, `ci_provider`).
  - Stack auto-detection in `project-bootstrap` (Python/FastAPI, TS/React/Node, React Native, Go, Java, Docker/IaC) with human confirmation and `--packs` override.
  - Priority wave 1 packs: `core`, `lang-python`, `lang-ts`, `api`, `web`; wave 2: `lang-go`, `mobile`, `lang-java`, `infra`, `data`, `ai-app` (order subject to OQ-3).
  - `ai-workflow upgrade [path] [--dry-run]`: diffs project `.ai-workflow.yml` version against installed `ai-workflow` version, previews additive/migration changes without overwriting customized user files, and prints migration notes.
  - `CHANGELOG.md` (Keep a Changelog + SemVer) in `~/.config/ai-workflow/`.
- **Out of Scope:**
  - Remote pack registries or downloading third-party packs from the internet (all packs are repo-tracked in `~/.config/ai-workflow/packs/`).

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- **Workspace-scoped skill activation:** Instead of loading every domain skill globally, `project-bootstrap` / `ai-workflow upgrade` links only the active packs' skills into the project (`.agents/skills/` for Antigravity workspace discovery; referenced via `AGENTS.md` / `.claude/skills/` for Claude Code), keeping global context at `+0` bytes.
- **Composition rules:** `pack.json` declares `requires` (e.g., `web` requires `core`), `commands` (verb mappings), `ci_jobs`, `doctor_checks`, and `context_footprint_estimate`. Conflicts between two packs exporting the same file path fail fast at schema validation (`tests/validate_schemas.py`).

**Proposed `GLOSSARY.md` additions:** `Workflow Pack`, `Project Manifest (.ai-workflow.yml)`, `Non-Destructive Upgrade`.

---

## 4. Acceptance Criteria (Falsifiable)

- **`S7.1` (Pack Schema & Zero-Duplication Validation):**
  - **Given:** All `packs/*/pack.json` manifests in `~/.config/ai-workflow/packs/`.
  - **When:** `python3 tests/validate_schemas.py --packs` runs.
  - **Then:** Exits `0`, confirming valid schemas, acyclic `requires` graph, no file-path collisions across packs, and zero `>= 50`-char duplication vs `GLOBAL_RULES.md`.
- **`S7.2` (Auto-Detection & Composed Bootstrap):**
  - **Given:** A temp repo containing `pyproject.toml` (with `fastapi`) and `package.json` (with `react`).
  - **When:** `project-bootstrap <tmp> --dry-run` runs.
  - **Then:** Proposes `packs: [core, lang-python, api, lang-ts, web]` and writes zero files; running without `--dry-run` writes `.ai-workflow.yml` with `workflow_version: "3.0.0"` and only the selected packs' templates.
- **`S7.3` (Non-Destructive `ai-workflow upgrade --dry-run`):**
  - **Given:** A v2.5 project (no `.ai-workflow.yml`, customized `AGENTS.md`).
  - **When:** `ai-workflow upgrade <tmp> --dry-run` runs.
  - **Then:** Exits `0`, reports `2.5 -> 3.0.0`, lists additive files as `[CREATE]`, marks customized `AGENTS.md` as `[MANUAL-MERGE]` (never overwritten), and leaves all files byte-identical.
- **`S7.4` (Idempotency):**
  - **Given:** An already-upgraded v3.0.0 project.
  - **When:** `ai-workflow upgrade <tmp>` runs a second time.
  - **Then:** Exits `0` with `0 changes`.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules; actively **reduces** per-project skill noise.
- **Compatibility:** Full backward compatibility for v2.5 projects lacking `.ai-workflow.yml` (treated as `workflow_version: "2.5.0"`, `packs: [core]`).

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: shared-contracts + irreversible-data (a faulty upgrade command could overwrite user-edited AGENTS.md or CI files)`. Mitigated by strict never-overwrite default, `--dry-run`, and idempotency tests.
- **Rollback:** Revert pack manifests and `upgrade` subcommand; existing `templates/` fallback remains intact during v3.0 transition.
- **Tests to add (`tests/`):**
  - `tests/test_packs_upgrade.sh`: verifies `S7.1`–`S7.4` in isolated temp repos.
  - Extend `tests/validate_schemas.py` with `--packs`.

---

## 7. Open Questions

- **OQ-3:** Priority order of language/domain packs (recommended: Wave 1 = Python/FastAPI + TS/React/Node; Wave 2 = Go, React Native, Java) — tracked in `docs/roadmap/open-questions.md`.
