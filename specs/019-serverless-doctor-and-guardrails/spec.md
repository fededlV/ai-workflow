# Specification: `019-serverless-doctor-and-guardrails`

- **Change ID:** `019-serverless-doctor-and-guardrails`
- **Status:** `Approved` <!-- Approved by human on 2026-12-10 after Round 2 Spec-Challenge READY FOR APPROVAL -->
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `bin/project-bootstrap`)
- **Surfaces:** `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `templates/AGENTS.md`, `templates/CLAUDE.md`, `templates/GEMINI.md`, `templates/GLOSSARY.md`, `bin/lib/detect_packs.py`, `bin/lib/wire_tasks.py`, `bin/lib/doctor.py`, `tests/test_smart_bootstrap.sh`, `tests/test_doctor.sh`, `VERSION`, `bin/project-bootstrap`, `bin/lib/upgrade.py`, `CHANGELOG.md`
- **Product Brief:** `N/A (Derived from empirical v3.2.0 dogfooding on production Cloudflare Workers + D1 + Hono repo finance-api)`
- **Target Release:** `v3.3.0`
- **Related ADRs:** `docs/adr/0002-pack-and-profile-architecture.md`, `docs/adr/0003-unified-command-contract-task-runner.md`
- **Baseline Commit:** `144290a` (tagged `v3.2.0`)
- **Created:** `2026-12-10`

---

## 1. Problem & Objective

Empirical dogfooding of `ai-workflow 3.2.0` against a production Cloudflare Workers + D1 + Hono repository (`finance-api`) revealed four concrete gaps in the workflow tooling:

1. **Serverless deploy configs & raw SQL schemas missing from `High-Risk Surfaces`:** `templates/AGENTS.md` covers `**/migrations/**`, but misses `**/wrangler.toml`, `**/wrangler.json`, `**/wrangler.jsonc`, `**/serverless.*`, `**/vercel.json`, `**/sst.config.*`, `**/samconfig.toml`, `**/db/*.sql`, `**/db/schema.*`, `**/*schema*.sql`, and `**/seed.sql` — leaving production bindings and raw schema files classified as Tier 1 (both at repo root and in monorepo subpackages).
2. **Raw SQL / D1 repos miss the `data` pack and Wrangler `build` auto-wiring:** `bin/lib/detect_packs.py` (`_scan_dir_signals`) only triggers `data` from ORM configs/deps (Prisma, Drizzle, SQLAlchemy, etc.), missing raw SQL projects with `migrations/*.sql` or `src/db/schema.sql`, and `SERVERLESS_FILES` omits `wrangler.json`. Meanwhile `bin/lib/wire_tasks.py` leaves `build` as a `TODO` stub even when `wrangler.toml`/`wrangler.json`/`wrangler.jsonc` is present.
3. **Misleading green from `ai-workflow doctor --project`:** `PROJ-CONTRACT` reports `PASS: All 10 Command Contract verbs declared in AGENTS.md` even when the configured task runner (`just` or `make`) is not installed in `PATH` and recipes in `justfile`/`Makefile` are still `TODO: ... exit 1` stubs.
4. **Stale version labels in rule & project template headers:** `templates/AGENTS.md` (`v2.6`), `templates/{CLAUDE,GEMINI,GLOSSARY}.md` (`v2.5`), and `rules/{GEMINI,claude-workflow-block}.md` (`v2.5`) display hardcoded legacy version numbers while `VERSION` is already `3.2.0`+.

**Objective:** Close all four gaps for **`v3.3.0`** — expanding `templates/AGENTS.md` `High-Risk Surfaces` with `**/`-prefixed serverless & SQL globs, removing stale hardcoded version labels from global rules and project templates, detecting raw SQL/D1 `data` repos (and `wrangler.json`) in `detect_packs.py`, auto-wiring local-only dry-run Wrangler `build` in `wire_tasks.py`, adding honest `PROJ-RUNNER` and `PROJ-STUBS` `[WARN]`/`[PASS]` checks in `doctor.py`, bumping `VERSION` and `CHANGELOG.md` to `3.3.0`, and passing `bash tests/run_all.sh` with strictly non-increasing global rule footprint (`<= 4569 B` Antigravity, `<= 4741 B` Claude).

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **Version-Agnostic Global Rule Headers (`T1a`):**
    - `rules/GEMINI.md`: remove ` v2.5` from line 1 (`# Antigravity Global Environment — AI-Workflow`).
    - `rules/claude-workflow-block.md`: remove ` v2.5` from line 2 (`# Claude Code Global Environment — AI-Workflow`).
    - Sync precondition & apply: verify `bin/ai-workflow sync-links --dry-run` shows `UPDATE_BLOCK: .../.claude/CLAUDE.md` as its only non-`NOOP` entry, then run `bin/ai-workflow sync-links` (strictly without `--with-hooks`) so `verify_budgets.py` passes with zero diff vs `rules/claude-workflow-block.md`.
  - **High-Risk Surfaces & Version-Agnostic Project Templates (`T1b`):**
    - `templates/AGENTS.md`:
      - Remove hardcoded `v2.6` from line 3 (`for **AI-Workflow**.`).
      - Add `**/`-prefixed serverless & raw SQL globs to the fenced `globs` block in `## High-Risk Surfaces` (matching both repo-root and monorepo subpackages via `hooks/pre-tool-guard.py:glob_match`):
        - `**/wrangler.toml`, `**/wrangler.json`, `**/wrangler.jsonc`, `**/serverless.*`, `**/vercel.json`, `**/sst.config.*`, `**/samconfig.toml`
        - `**/db/*.sql`, `**/db/schema.*`, `**/*schema*.sql`, `**/seed.sql` *(scoped to SQL/schema files so ordinary query code under `src/db/` is not over-classified as Tier 3)*.
    - `templates/CLAUDE.md`, `templates/GEMINI.md`, `templates/GLOSSARY.md`: remove stale `v2.5` version labels from their headers/intro lines while preserving all required domain terms tested by `tests/test_t3_templates.sh`.
  - **Raw SQL / D1 `data` Pack Detection (`bin/lib/detect_packs.py`, `T1b`):**
    - Add `"wrangler.json"` to `SERVERLESS_FILES`.
    - In `_scan_dir_signals`, detect `data` pack (and set `found_any = True`) when regular (non-symlink) raw SQL files exist:
      - `migrations/` directory (regular dir, `not is_symlink()`) containing at least one regular (`_is_regular_file`) `*.sql` file (`signal: file:<prefix>migrations/*.sql`).
      - OR any regular file (`_is_regular_file`) at `schema.sql`, `db/schema.sql`, or `src/db/schema.sql` (`signal: file:<prefix><rel>`), ensuring no parent directory component (`db/`, `src/`, `src/db/`) is a symlink.
    - Preserves `minimal` file-count budget (`<= 10` files for single-domain `in-progress` repos; `data` has `skills: []`).
  - **Local-Only Wrangler Dry-Run `build` Auto-Wiring (`bin/lib/wire_tasks.py`, `T1b`):**
    - After reading `package.json` scripts (so an explicit `package.json` `build` script always takes precedence), if `wrangler.toml`, `wrangler.json`, or `wrangler.jsonc` is a regular file in `target`, wire `build` via `recipes.setdefault("build", cmd)` using the detected Node package manager (`_detect_node_pm(target)`):
      - `pnpm` / `yarn` → `<pm> exec wrangler deploy --dry-run --outdir .wrangler/dry-run`
      - `bun` → `bun run wrangler deploy --dry-run --outdir .wrangler/dry-run`
      - `npm` → `npx --no-install wrangler deploy --dry-run --outdir .wrangler/dry-run`
    - Uses `--no-install` / `<pm> exec` (never downloads unpinned packages from npm) and `--dry-run --outdir .wrangler/dry-run` (no remote mutation).
  - **Honest `doctor --project` Command Contract Checks (`bin/lib/doctor.py`, `T2`):**
    - Keep `PROJ-CONTRACT` unchanged for backward compatibility.
    - Helper for bounded non-symlink regular-file reads (`lstat` check: `not path.is_symlink() and path.is_file()`, reading at most `65536` bytes):
      - Determine active runner file: if `.ai-workflow.yml` is a regular non-symlink file matching anchored line regex `^task_runner:\s*['"]?(just|make)['"]?\s*$` (invalid/absent values fall back to default, never `FAIL`), prefer that runner if its corresponding file (`justfile` / `Makefile`) exists as a regular non-symlink file; otherwise prefer `("just", "justfile")` if `justfile` is a regular non-symlink file, else `("make", "Makefile")` if `Makefile` is a regular non-symlink file.
    - When an active runner file is present, emit:
      - **`PROJ-RUNNER`**: `PASS` if `shutil.which(runner)` is found (`Task runner '<runner>' is installed`); `WARN` if missing (`Task runner '<runner>' is not installed in PATH`, fix hint for installing `<runner>` or `--task-runner make`).
      - **`PROJ-STUBS`**: Scan the active runner file (bounded non-symlink read) for `r"TODO:\s*configure\s+'([a-z0-9-]+)'"`, filtering matches to `REQUIRED_VERBS` (deduplicated, in `REQUIRED_VERBS` order). If 0 matches → `PASS` (`All 10 Command Contract verbs in <runner_file> are wired (0 TODO stubs)`); if `>= 1` → `WARN` (`<N>/10 Command Contract verbs in <runner_file> are still TODO stubs: <csv>`, fix: `Replace TODO stubs in <runner_file> with real project commands`).
    - Both checks emit `PASS` or `WARN` (never `FAIL`), preserving `summary.fail == 0` on freshly bootstrapped repos (`S17.4`), while `doctor --project` will now exit `3` (`WARN`) on freshly bootstrapped repos until TODO stubs are wired and the runner is installed.
    - Authorized test update (`B2`): update `tests/test_doctor.sh` `S2.1` fixture to wire its `justfile` (replacing TODO stubs) and provide a mock `just` on `PATH` so `S2.1` continues asserting `exit 0` on a genuinely clean project.
  - **Release `v3.3.0` Metadata & Tests (`T2`):**
    - `VERSION`: bump `3.2.0` → `3.3.0`; update fallbacks in `bin/project-bootstrap:19` and `bin/lib/upgrade.py:100-101` to `3.3.0`.
    - `CHANGELOG.md`: keep `## [3.2.0] - 2026-12-09` untouched; add `## [3.3.0] - 2026-12-10` documenting `specs/019` under `### Added` and a `### Changed` entry noting that `ai-workflow doctor --project` now exits `3` (`WARN`) on freshly bootstrapped repositories when `just`/`make` is missing from `PATH` or Command Contract verbs remain TODO stubs.
- **Out of Scope:**
  - `GLOBAL_RULES.md:1` and `plugins/sdlc-studio/plugin.json:4` (historical spec/plugin schema markers kept untouched to minimize Tier 3 surface area).
  - Modifying `hooks/pre-tool-guard.py` (protected by `SELF_PROTECTION`; `**/wrangler.*` edits are already protected by `templates/AGENTS.md` `## High-Risk Surfaces`).
  - Modifying `finance-api` itself, pushing to a remote, or creating the `v3.3.0` git tag.

---

## 3. Acceptance Criteria (Falsifiable)

- **`S19.1` (Serverless/SQL High-Risk Surfaces, Monorepo Glob Match & Version-Agnostic Headers):**
  - **Given:** Updated `rules/GEMINI.md`, `rules/claude-workflow-block.md` (synced to `~/.claude/CLAUDE.md`), `templates/AGENTS.md`, `templates/CLAUDE.md`, `templates/GEMINI.md`, and `templates/GLOSSARY.md`.
  - **When:** Inspecting the files, running `hooks/pre-tool-guard.py`'s `glob_match` on `apps/api/wrangler.toml` and `src/db/schema.sql`, and running `python3 -B tests/verify_budgets.py` + `bash tests/test_t3_templates.sh`.
  - **Then:**
    - `templates/AGENTS.md` contains `**/wrangler.toml`, `**/wrangler.json`, `**/wrangler.jsonc`, `**/serverless.*`, `**/vercel.json`, `**/sst.config.*`, `**/samconfig.toml`, `**/db/*.sql`, `**/db/schema.*`, `**/*schema*.sql`, and `**/seed.sql` inside `## High-Risk Surfaces` `globs`, and zero `v2.6`.
    - `glob_match("apps/api/wrangler.toml", "**/wrangler.toml")` and `glob_match("src/db/schema.sql", "**/db/schema.*")` both return `True`.
    - `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `templates/CLAUDE.md`, `templates/GEMINI.md`, and `templates/GLOSSARY.md` contain zero `v2.5`.
    - `verify_budgets.py` exits `0` with zero diff vs `rules/claude-workflow-block.md` and strictly non-increasing global rule footprint (`<= 4569 B` Antigravity, `<= 4741 B` Claude); `test_t3_templates.sh` exits `0`.

- **`S19.2` (Raw SQL / D1 `data` Detection, Symlink Rejection & Wrangler Dry-Run `build` Wiring):**
  - **Given:** Three isolated temp git repos (`in-progress`):
    - **Fixture A (migrations-only):** `wrangler.toml`, `migrations/0001_init.sql`, `package.json` with `hono` and no `build` script.
    - **Fixture B (schema-only + explicit build):** `wrangler.jsonc`, `src/db/schema.sql`, `package.json` with `hono` and `"build": "vite build"`.
    - **Fixtures C1–C3 (symlink traps, each with `package.json` containing `hono`):** C1 symlinked `migrations/`, C2 real `migrations/` containing a symlinked `0001.sql`, C3 symlinked `src/db/` plus symlinked `schema.sql`.
  - **When:** Running `bin/lib/detect_packs.py --json` and `ai-workflow init --yes` on Fixtures A, B, and C (in `tests/test_smart_bootstrap.sh`).
  - **Then:**
    - Fixture A detects `packs=[core,lang-ts,api,data]`, trait `serverless`, signal `file:migrations/*.sql`; `init --yes` creates `<= 10` files (`minimal`); generated `justfile` wires `build:` to `npx --no-install wrangler deploy --dry-run --outdir .wrangler/dry-run`.
    - Fixture B detects `data` with signal `file:src/db/schema.sql` and preserves `npm run build` in `justfile`.
    - Fixture C does NOT detect `data` (all symlinked SQL paths rejected).

- **`S19.3` (Honest `doctor --project` Runner & Stub Checks):**
  - **Given:** A temp project bootstrapped with `ai-workflow init --yes` (producing a `justfile` with TODO stubs), tested under:
    - (a) a dedicated `NO_JUST_BIN` `PATH` containing symlinks to only `bash`, `python3`, `git`, `jq` (asserting `! command -v just` first);
    - (b) `PATH` with an executable mock `just` prepended;
    - (c) after writing `.gitignore` (with `.env*`, `*.pem`, `*.key`) and replacing all `TODO: configure '...'` lines in `justfile` (with mock `just` on `PATH`).
  - **When:** Running `ai-workflow doctor --project <repo> --json` in `tests/test_doctor.sh`.
  - **Then:**
    - (a) exits `3`, `summary.fail == 0`, `PROJ-RUNNER` has `status == "WARN"`, and `PROJ-STUBS` has `status == "WARN"` with `<N>/10` stub verbs (excluding `fmt-fix`).
    - (b) `PROJ-RUNNER` has `status == "PASS"`.
    - (c) exits `0`, `PROJ-STUBS` has `status == "PASS"` (`0 TODO stubs`).
    - `S2.1` in `tests/test_doctor.sh` (with wired `justfile` + mock `just`) exits `0`.

- **`S19.4` (`v3.3.0` Metadata, Full Regression & Zero Side Effects):**
  - **Given:** All slices (`T1a`, `T1b`, `T2`) committed.
  - **When:** Running `bin/ai-workflow version`, `bash tests/run_all.sh`, and `python3 -B tests/verify_budgets.py`.
  - **Then:** `bin/ai-workflow version` prints `ai-workflow 3.3.0`; `CHANGELOG.md` preserves `## [3.2.0] - 2026-12-09` and adds `## [3.3.0] - 2026-12-10` with `### Changed` note for `doctor --project` exit `3`; `run_all.sh` exits `0` (`ALL SUITES PASSED T0–T5`, `S13.4` zero side effects); `verify_budgets.py` exits `0`.

---

## 4. Non-Functional Requirements (NFRs)

- **Context Budget:** Global rule footprint strictly decreases (`-5 B` each in `rules/GEMINI.md` and `rules/claude-workflow-block.md`, `<= 4569 B` Antigravity / `<= 4741 B` Claude).
- **Security:** `detect_packs.py` and `doctor.py` reject symlinks (bounded non-symlink reads); `wire_tasks.py` never downloads unpinned packages (`--no-install` / `<pm> exec`) and performs no remote mutation (`--dry-run --outdir .wrangler/dry-run`); `doctor.py` remains 100% read-only.

---

## 5. Rollback

- **Rule headers (`T1a`):** Revert `T1a` and re-run `bin/ai-workflow sync-links` (no `--with-hooks`) to restore the prior `~/.claude/CLAUDE.md` managed block (`~/.gemini/GEMINI.md` reverts automatically as a symlink).
- **Feature & release slices (`T1b`, `T2`):** Revert via `git revert <T1b>^..<T2>`.
