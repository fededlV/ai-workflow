# Specification: `007-packs-and-profiles`

- **Change ID:** `007-packs-and-profiles`
- **Status:** `Approved` (by `fede`, `2026-11-27`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces `bin/ai-workflow` and `bin/project-bootstrap` in `~/.config/ai-workflow/AGENTS.md`; requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Surfaces:** `VERSION`, `CHANGELOG.md`, `GLOSSARY.md`, `bin/ai-workflow`, `bin/project-bootstrap`, `bin/lib/detect_packs.py`, `bin/lib/upgrade.py`, `packs/**`, `tests/validate_schemas.py`, `tests/test_packs_upgrade.sh`, `tests/run_all.sh`
- **IDs Covered:** `A-02`, `A-06`, `E-04` (partial)
- **Target Release:** `v3.0`
- **Related ADRs:** `docs/adr/0002-pack-and-profile-architecture.md` (`Accepted`), `docs/adr/0003-unified-command-contract-task-runner.md` (`Accepted`)

---

## 1. Problem & Objective

1. **Monolithic templates & context bloat (`A-02`):** Adding language- and domain-specific rules, CI jobs, and skills globally breaks the `<= 10,000`-byte global budget and loads irrelevant guidance into every project.
2. **No safe upgrade path (`A-06`):** Projects bootstrapped under v2.5–v2.7 have no recorded workflow version, no `CHANGELOG.md` or `VERSION` file in `ai-workflow`, and no non-destructive `ai-workflow upgrade` command to adopt v3.0 changes safely.

**Objective:** Implement a modular, collision-free pack/profile system (`core` + Wave 1 `lang-python`, `lang-ts`, `api`, `web` + Wave 2 skeletons `lang-go`, `mobile`, `lang-java`, `data`, `ai-app`; `infra` owned by `specs/010`) declared per project in `.ai-workflow.yml`, plus SemVer-tracked non-destructive `ai-workflow upgrade`.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - Canonical `VERSION` file at repo root (`3.0.0`) and `CHANGELOG.md` (Keep a Changelog + SemVer).
  - Pack directory layout `packs/<name>/pack.json`, `packs/<name>/files/**` (exported project files), and optional `packs/<name>/skills/<skill>/SKILL.md` (pack-scoped skills, `<= 40` lines).
    - **Required `pack.json` keys:** `name` (matches directory name), `version` (SemVer), `kind` (`core | lang | domain`), `description` (non-empty string), `requires` (list of pack names), `exports` (list of relative paths under `files/`), `skills` (list of skill names under `skills/`), `commands` (object mapping Contract verbs to stack hints).
  - **Collision-free destination model:** All language-pack container/devcontainer files use namespaced paths (`docker/<lang>.Dockerfile`, `docker/<lang>.dockerignore`, `.devcontainer/<lang>/devcontainer.json`) while `core` owns shared root files (`.editorconfig`, CI workflows). Any two packs exporting the same relative destination path — OR any pack exporting a path already owned by base `templates/` — MUST fail `validate_schemas.py --packs` immediately.
  - Project manifest `.ai-workflow.yml` (parsed via PyYAML `>= 6.0`, already installed): `workflow_version` (SemVer), `entry_mode` (from `bin/lib/detect_mode.py`), `packs[]` (ordered by `kind` precedence `core < lang < domain`, then `requires`-topological order, tie-broken alphabetically), `task_runner` (`just` default | `make`, per **OQ-4 Accepted**, records local developer runner preference while CI uses zero-install `make`), `ci_provider` (`both` default | `github-actions` | `gitlab-ci`, per **OQ-1 Accepted** — filters `.github/workflows/ci.yml` and `.gitlab-ci.yml` during bootstrap/upgrade).
  - Deterministic stack auto-detection (`bin/lib/detect_packs.py`, stdlib-only, `python3 -B`) wired into `bin/project-bootstrap` (`--packs <csv>` override, `--dry-run`, `--yes`):
    - Always includes `core`.
    - `pyproject.toml` / `requirements.txt` → `lang-python` (plus `api` if `fastapi`/`flask`/`django` found).
    - `package.json` / `tsconfig.json` → `lang-ts` (plus `web` if `react`/`vue`/`svelte`/`next`/`vite` found; plus `mobile` if `react-native`/`expo` found; plus `api` if `express`/`fastify`/`nestjs` found).
    - `go.mod` → `lang-go`; `pom.xml`/`build.gradle*` → `lang-java`.
  - **Portable pack-scoped skill copying (zero global bloat):** `project-bootstrap` and `ai-workflow upgrade` **copy** (never symlink to `$HOME/.config`) each active pack's `skills/<skill>/` into `<project>/.agents/skills/<skill>/` and `<project>/.claude/skills/<skill>/` after realpath containment verification (compatible with CI and bootstrap's no-symlink rule).
  - **Non-destructive `ai-workflow upgrade [path] [--dry-run] [--packs <csv>]` (`bin/lib/upgrade.py`):**
    - Reads installed version from `$AI_WORKFLOW_ROOT/VERSION`.
    - Projects lacking `.ai-workflow.yml` are treated as baseline `"2.x-legacy"` (default `packs: [core]`, `entry_mode` detected via `detect_mode.py`) — never mis-labeled as `2.5.0`. Non-SemVer `workflow_version` values in `.ai-workflow.yml` exit `4` (`MANIFEST_INVALID`).
    - `--packs <csv>` **merges** (additive union) with existing manifest packs (never silently removes already-enabled packs).
    - Refuses downgrades (`project workflow_version > installed VERSION` → exit `9` `VERSION_STATE_INVALID`).
    - Runs the same symlink/path-escape preflight as `project-bootstrap` before any write (`exit 6` `BOUNDARY_VIOLATION`).
    - **Customized-file detection:** compares SHA-256 of each existing file against the currently shipped template/pack file. Identical → `[UNCHANGED]`; absent → `[CREATE]`; different → `[MANUAL-MERGE]` (**never overwritten**, exits `0` with advisory summary). *(Known v3.0 limitation: original install-time hashes are not persisted in `.ai-workflow.yml` yet, so future v3.1 template edits conservatively surface as `[MANUAL-MERGE]` rather than auto-overwriting.)*
    - Non-dry-run mode writes only `[CREATE]` files and atomically writes/updates `.ai-workflow.yml` (`workflow_version: "<VERSION>"`), printing a clear `[MANUAL-MERGE]` list; a second run exits `0` with `STATUS: OK (0 changes)`.
  - Wave 1 packs (`core`, `lang-python`, `lang-ts`, `api`, `web`) and Wave 2 pack skeletons (`lang-go`, `mobile`, `lang-java`, `data`, `ai-app`) — Wave order sets build order only (**OQ-3 Accepted**).
  - Add glossary terms to `GLOSSARY.md`: `Workflow Pack`, `Project Manifest (.ai-workflow.yml)`, `Non-Destructive Upgrade`.
- **Out of Scope:**
  - `infra` pack (explicitly owned by `specs/010-cloud-iac-and-finops`).
  - Remote pack registries or network downloads.

---

## 3. Proposed Design & CLI Exit Codes

| Exit Code | Token | Trigger |
| :---: | :--- | :--- |
| `0` | — | Success (`validate_schemas.py --packs`, `detect_packs.py`, `project-bootstrap`, `ai-workflow upgrade`) |
| `1` | `SCHEMA_ERROR` | Invalid `pack.json`, `requires` cycle, duplicate exported file path, or `.md` prose duplication |
| `2` | `USAGE_ERROR` | Unknown flag or missing argument |
| `3` | `PACK_NOT_FOUND` | Unknown pack name in `--packs` or `.ai-workflow.yml` |
| `4` | `MANIFEST_INVALID` | Malformed YAML or missing required fields in `.ai-workflow.yml` |
| `6` | `BOUNDARY_VIOLATION` | Symlink destination or resolved path escape during bootstrap or upgrade |
| `9` | `VERSION_STATE_INVALID` | Target `.ai-workflow.yml` has `workflow_version` newer than installed `VERSION` (refuse downgrade) |

---

## 4. Acceptance Criteria (Falsifiable)

- **`S7.1` (Pack Schema, Cycle, Collision & `.md` Anti-Duplication — Positive + Negative):**
  - **Given:** All `packs/*/pack.json` manifests in `~/.config/ai-workflow/packs/`.
  - **When:** `python3 tests/validate_schemas.py --packs` runs.
  - **Then:** Exits `0` (all required `pack.json` keys valid, acyclic `requires`, zero exported file-path collisions across packs or vs `templates/`, valid `<= 40`-line pack skills, zero `>= 50`-char `.md` prose duplication vs `GLOBAL_RULES.md`). Negative tests via `AI_WORKFLOW_PACKS_DIR` prove a missing required key, a `requires` cycle, and two packs exporting the same file path all exit `1`.
- **`S7.2` (Deterministic Auto-Detection & Composed Bootstrap):**
  - **Given:** A temp repo containing `pyproject.toml` (with `fastapi`) and `package.json` (with `react`).
  - **When:** `project-bootstrap <tmp> --dry-run` runs, followed by `project-bootstrap <tmp> --yes`.
  - **Then:** `--dry-run` proposes exact `kind`-then-alphabetical list `[core, lang-python, lang-ts, api, web]` and writes zero files; apply writes `.ai-workflow.yml` (`workflow_version: "3.0.0"`, `task_runner: just`, `ci_provider: both`, `packs: [core, lang-python, lang-ts, api, web]`), copies only selected packs' files and pack skills into `.agents/skills/` and `.claude/skills/` (regular files, zero symlinks). Unknown `--packs bogus` exits `3` (`PACK_NOT_FOUND`).
- **`S7.3` (Non-Destructive `ai-workflow upgrade` & Security Guards):**
  - **Given:** A legacy repo lacking `.ai-workflow.yml` with a customized `AGENTS.md`.
  - **When:** `ai-workflow upgrade <tmp> --dry-run` runs, followed by `ai-workflow upgrade <tmp>`.
  - **Then:** `--dry-run` exits `0`, prints `2.x-legacy -> 3.0.0`, marks additive files `[CREATE]` and customized `AGENTS.md` as `[MANUAL-MERGE]`, and leaves every file byte-identical; apply exits `0`, writes `[CREATE]` files + `.ai-workflow.yml`, and preserves customized `AGENTS.md` byte-identically. Malformed YAML or non-SemVer `workflow_version` exits `4`; `workflow_version: "9.9.9"` exits `9`; symlink destination exits `6`.
- **`S7.4` (Idempotency):**
  - **Given:** An already-upgraded `3.0.0` project.
  - **When:** `ai-workflow upgrade <tmp>` runs a second time.
  - **Then:** Exits `0` with `STATUS: OK (0 changes)`.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules; pack skills are copied into project `.agents/skills/` and `.claude/skills/` only for selected packs.
- **Compatibility:** Full backward compatibility for v2.5–v2.7 projects lacking `.ai-workflow.yml` (`2.x-legacy`, `packs: [core]`).

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: shared-contracts + irreversible-data (a faulty upgrade could overwrite customized AGENTS.md or CI files)`. Mitigated by SHA-256 comparison, strict `[MANUAL-MERGE]` never-overwrite guarantee, symlink preflight (`exit 6`), and downgrade refusal (`exit 9`).
- **Rollback:** Revert pack manifests and `upgrade` subcommand; `templates/` fallback remains intact.
- **Tests to add/update (`tests/`):**
  - `tests/test_packs_upgrade.sh`: validates `S7.1`–`S7.4` (positive + negative cycle, collision, unknown pack, malformed manifest, downgrade refusal, symlink escape).
  - Extend `tests/validate_schemas.py` with `--packs` + `AI_WORKFLOW_PACKS_DIR`.
  - Register `tests/test_packs_upgrade.sh` in `tests/run_all.sh` and re-run `tests/test_entry_modes.sh`.

---

## 7. Open Questions

- None blocking (**OQ-1**, **OQ-3**, **OQ-4** resolved `2026-11-27`).
