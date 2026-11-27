# Specification: `004-brownfield-entry-modes`

- **Change ID:** `004-brownfield-entry-modes`
- **Status:** `Approved` (by `fede`, `2026-11-27`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces `bin/project-bootstrap` and `bin/ai-workflow` in `~/.config/ai-workflow/AGENTS.md`; requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Surfaces:** `bin/project-bootstrap`, `bin/ai-workflow`, `bin/lib/detect_mode.py`, `prompts/architect/reverse-spec.md`, `prompts/reviewer/health-audit.md`, `prompts/README.md`, `templates-optional/entry-modes/**`, `plugins/sdlc-studio/skills/sdlc-intake-and-spec/SKILL.md`, `GLOSSARY.md`, `tests/test_entry_modes.sh`, `tests/test_t2_ai_delegate.sh`, `tests/run_all.sh`
- **IDs Covered:** `A-01`, `E-04` (partial)
- **Target Release:** `v2.7`
- **Related ADRs:** `docs/adr/0002-pack-and-profile-architecture.md` (`Accepted`)

---

## 1. Problem & Objective

`bin/project-bootstrap` and `ai-workflow init` currently duplicate scaffolding logic and copy static templates blindly without distinguishing whether a repository is:
1. **Greenfield** (empty / brand-new repo needing Product Brief, NFRs, Stack ADR, and Command Contract from commit 1).
2. **In-Progress** (active repo with code but missing `AGENTS.md`/`GLOSSARY.md`/ADRs/specs, needing **reverse-spec** reconstruction and doc-vs-code discrepancy reporting).
3. **Legacy / Production** (deployed software needing a single-pass **Onboarding & Health Audit** covering 8 axes, outputting an Impact × Effort × Risk prioritized backlog + characterization-test plan + *strangler fig* strategy).

**Objective:** Unify `ai-workflow init` onto `bin/project-bootstrap`, add deterministic entry-mode detection (`bin/lib/detect_mode.py`) with `--dry-run`, `--mode`, `--yes`, symlink/path-traversal guards, backup-on-`--force`, and dedicated read-only audit & reverse-spec prompts and optional mode-specific templates.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - Deterministic mode detector (`bin/lib/detect_mode.py`, stdlib-only, run with `python3 -B`): inspects git tags, deploy/infra manifests, source files, and commit count using an ordered precedence table to propose `greenfield | in-progress | legacy`, with `--json` output (`mode`, `signals[]`, `warnings[]`).
  - Unified `bin/project-bootstrap [target-dir] [--dry-run] [--mode greenfield|in-progress|legacy] [--force] [--yes]`:
    - Root resolution: resolves `AI_WORKFLOW_ROOT` env var, falling back to `$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)` (same pattern as `bin/ai-workflow`), so tests can override `HOME` + `AI_WORKFLOW_ROOT` cleanly without touching real `$HOME`.
    - `ai-workflow init` delegates directly to `bin/project-bootstrap` (single source of truth).
    - `--dry-run` performs **zero** filesystem writes (no `mkdir -p`, no files created/modified).
    - Symlink & path-traversal protection: refuses to write to any symlink destination (`[ -L "$dest" ]`, including dangling symlinks) or any resolved parent outside `realpath(TARGET_DIR)` (exit `6` `BOUNDARY_VIOLATION`).
    - `--force` backs up overwritten files to `$HOME/.ai-setup-backup/bootstrap-<timestamp>/` before overwriting.
    - Non-interactive safety: prompts for confirmation only when stdin is a TTY and neither `--mode`, `--yes`, nor `--dry-run` is set; non-TTY invocations proceed cleanly with the detected mode without hanging.
  - Mode-specific templates placed under `templates-optional/entry-modes/{greenfield,in-progress,legacy}/` (never inside `templates/`, so unrelated repos never receive wrong-mode files):
    - `greenfield/`: `docs/product-brief.md`, `docs/adr/0001-stack.md`.
    - `in-progress/`: `docs/reverse-spec-report.md`.
    - `legacy/`: `docs/health-audit-report.md`, `specs/000-characterization-baseline/spec.md`.
  - Two read-only prompts (`<= 60` lines, valid frontmatter, enforced `plan` mode via `ai-delegate`):
    - `prompts/architect/reverse-spec.md` (`v1`) — reconstructs `AGENTS.md`, `GLOSSARY.md`, retroactive ADRs, and **Doc-vs-Code Discrepancies**.
    - `prompts/reviewer/health-audit.md` (`v1`) — single-pass 8-axis audit + Impact × Effort × Risk backlog + characterization plan + strangler fig roadmap.
  - Concise entry-mode routing pointer in `plugins/sdlc-studio/skills/sdlc-intake-and-spec/SKILL.md` (zero prose duplication).
  - Add glossary terms to `GLOSSARY.md`: `Entry Mode (Greenfield / In-Progress / Legacy)`, `Reverse-Spec`, `Onboarding Health Audit`, `Strangler Fig Plan`.
- **Out of Scope:**
  - Automatically editing or refactoring legacy production code during onboarding (strictly read-only analysis).
  - `prompts/product/brief.md` prompt (owned by `specs/009-expanded-sdlc-roles` in `v3.0`; `v2.7` greenfield scaffolds the static `docs/product-brief.md` template only).
  - Persisting `entry_mode` into `.ai-workflow.yml` (owned by `specs/007-packs-and-profiles` per ADR 0002; `004` exposes mode via CLI stdout / `--json`).

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

### 3.1 Ordered Mode Detection Precedence (`bin/lib/detect_mode.py`)

Evaluated top-to-bottom; first matching rule wins (deterministic on conflicting signals):

| Priority | Mode | Detection Signals | Optional Templates Copied (`templates-optional/entry-modes/<mode>/`) | Read-Only Prompt |
| :---: | :--- | :--- | :--- | :--- |
| **1** | `legacy` | Any git tag matching `^(v)?[0-9]+\.[0-9]+` OR any deploy/infra manifest (`Dockerfile`, `docker-compose.yml`, `compose.yml`, `k8s/`, `helm/`, `netlify.toml`, `vercel.json`, `fly.toml`, `terraform/`, `*.tf`, or `.github/workflows/*.{yml,yaml}`/`.gitlab-ci.yml` containing `deploy:`/`stage: deploy`/`deployment`) | `docs/health-audit-report.md`, `specs/000-characterization-baseline/spec.md` | `reviewer/health-audit` |
| **2** | `in-progress` | Not `legacy`, AND (`>= 1` source file under `src/`, `app/`, `cmd/`, `lib/`, `pkg/`, `internal/`, `packages/`, or top-level `*.{py,ts,tsx,js,jsx,go,rs,java}` OR git commit count `> 3`) | `docs/reverse-spec-report.md` | `architect/reverse-spec` |
| **3** | `greenfield` | Default when neither `legacy` nor `in-progress` matches (e.g., empty dir, or `<= 3` commits with no source files and no deploy manifests) | `docs/product-brief.md`, `docs/adr/0001-stack.md` | *(deferred to `009`)* |

**Edge cases in `detect_mode.py`:**
- Non-git directory, subdirectory of a parent git repo (where `realpath(git rev-parse --show-toplevel) != realpath(target_dir)`), or `git` binary absent: exits `0`, appends `"no_git_repo"` / `"nested_git_subdir"` / `"git_unavailable"` to `warnings[]`, and classifies purely by filesystem signals (never leaking parent repo tags/commits).
- Shallow clone (`.git/shallow` exists): exits `0`, appends `"shallow_clone"` to `warnings[]`, classifies by tags + filesystem signals.
- Non-existent target directory: in `detect_mode.py`, exits `3` (`PATH_NOT_FOUND`); in `project-bootstrap --dry-run`, classifies as `greenfield` with warning `"target_dir_missing"` and writes zero directories/files.

### 3.2 CLI Exit Codes & Error Tokens

| Exit Code | Token | Trigger |
| :---: | :--- | :--- |
| `0` | `ABORTED` (optional) | Success (`detect_mode.py`, `project-bootstrap`, `ai-workflow init`), or user answers "no" at TTY confirmation (`ABORTED`, zero writes) |
| `1` | `TEMPLATES_MISSING` | Resolved templates directory does not exist |
| `2` | `USAGE_ERROR` | Unknown flag, missing flag value, or invalid `--mode` value |
| `3` | `PATH_NOT_FOUND` | `detect_mode.py` given a non-existent directory |
| `6` | `BOUNDARY_VIOLATION` | Destination is a symlink (including dangling) or resolved parent escapes `TARGET_DIR` |

Both Antigravity and Claude Code run the exact same CLI (`ai-workflow init` / `project-bootstrap`) and invoke `architect/reverse-spec` and `reviewer/health-audit` via `ai-workflow prompts resolve` or `ai-delegate --prompt-id ...` (automatically enforced read-only `plan` mode by role prefix in `bin/ai-delegate`).

---

## 4. Acceptance Criteria (Falsifiable)

- **`S4.1` (Deterministic Mode Detection & Edge Cases):**
  - **Given:** Six temp directories: (a) empty git repo, (b) repo with `src/app.py` and 10 commits (no tags/deploy), (c) repo with `src/app.py`, `Dockerfile`, and tag `v1.2.0`, (d) repo with `src/app.py` and 2 commits, (e) repo with tag `1.2.0` (no `v` prefix), (f) non-git directory with `Dockerfile`.
  - **When:** `python3 -B bin/lib/detect_mode.py <dir> --json` runs on each.
  - **Then:** Returns `greenfield`, `in-progress`, `legacy`, `in-progress`, `legacy`, and `legacy` (with `"no_git_repo"` in `warnings[]`) respectively, each with non-empty `signals[]` and exit `0`, completing in `< 300ms` per repo.
- **`S4.2` (Zero-Write `--dry-run`, Non-TTY, and `--force` Backup):**
  - **Given:** (a) An existing legacy repo with `README.md`, `Dockerfile`, no `AGENTS.md`, and (b) a non-existent target path `/tmp/.../new-repo`.
  - **When:** `project-bootstrap <dir> --dry-run` runs on both with non-TTY stdin (verified in `T1b`), and `ai-workflow init <dir> --dry-run` runs after CLI unification (verified in `T3`).
  - **Then:** Exits `0` without hanging, prints detected mode and `[CREATE]` plan, and creates/modifies **zero** files or directories on disk. Running with `--force` on an existing `AGENTS.md` (with isolated `HOME` + `AI_WORKFLOW_ROOT`) backs up the original under `$HOME/.ai-setup-backup/bootstrap-*` before overwriting.
- **`S4.3` (Prompt Schema & Read-Only Enforcement):**
  - **Given:** `prompts/architect/reverse-spec.md` and `prompts/reviewer/health-audit.md`.
  - **When:** `python3 tests/validate_schemas.py` and `bash tests/test_t2_ai_delegate.sh` run.
  - **Then:** Both exit `0`; both prompts are `<= 60` lines with valid YAML frontmatter, and `ai-delegate` enforces `--permission-mode plan` for both prompt IDs.
- **`S4.4` (Health Audit Template Structure & Mode Isolation):**
  - **Given:** `templates-optional/entry-modes/legacy/docs/health-audit-report.md` and a bootstrapped `greenfield` repo.
  - **When:** `bash tests/test_entry_modes.sh` runs.
  - **Then:** Template contains all 8 audit axes (Architecture, Tech Debt, Security, Dependencies, Infra, Observability, Tests, Docs), Impact × Effort × Risk table, Characterization Test Plan, and Strangler Fig Plan; a greenfield bootstrap does **not** copy `health-audit-report.md`.
- **`S4.5` (Symlink & Path-Traversal Rejection):**
  - **Given:** A target repo containing (a) a dangling symlink `AGENTS.md -> /tmp/outside-file` and (b) a symlinked directory `docs -> /tmp/outside-dir`.
  - **When:** `project-bootstrap <dir> --mode legacy --yes` runs.
  - **Then:** Exits `6` with `BOUNDARY_VIOLATION` on stderr and writes **zero** bytes to `/tmp/outside-file` or `/tmp/outside-dir`.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules (`GLOBAL_RULES.md`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`).
- **Safety:** Strictly non-destructive (`--dry-run` zero writes; never overwrites without `--force` + backup; symlink/path-escape hard-blocked with exit `6`).
- **Performance:** `detect_mode.py` completes in `< 300ms` (verified via timed assertion in `tests/test_entry_modes.sh`).

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: shared-contracts (unifying ai-workflow init with project-bootstrap and modifying CLI flags could break existing callers)`. Mitigated by preserving positional `[target-dir]` + `--force` compatibility and testing both entrypoints in `tests/test_entry_modes.sh`.
- **Rollback:** Revert commits; `project-bootstrap` and `ai-workflow init` return to v2.6 behavior.
- **Tests to add/update (`tests/`):**
  - `tests/test_entry_modes.sh`: validates `S4.1`, `S4.2`, `S4.4`, `S4.5`, exit codes, invalid `--mode` (`2`), and `< 300ms` timing.
  - `tests/test_t2_ai_delegate.sh`: asserts read-only `plan` mode for `architect/reverse-spec` and `reviewer/health-audit` (`S4.3`).
  - `tests/run_all.sh`: registers `tests/test_entry_modes.sh`.

---

## 7. Open Questions

- None blocking.
