# Specification: `token-budget-reform`

- **Change ID:** `token-budget-reform`
- **Tier:** `Tier 3 (Critical — touches High-Risk Surfaces: GLOBAL_RULES.md, rules/GEMINI.md, rules/claude-workflow-block.md, ~/.claude/CLAUDE.md, ~/.gemini/config/rules/, bin/ai-workflow, ~/.gentle-ai/state.json)`
- **Status:** `Approved`
- **Approved By:** `fede`
- **Approval Date:** `2026-11-27`
- **Created:** `2026-11-27`

---

## 1. Objective

Reduce the always-loaded global context token footprint for both **Antigravity** (currently ~13.7k tokens in global rules, ~14.6k with `AGENTS.md`) and **Claude Code** (currently ~24.0k tokens in `~/.claude/CLAUDE.md`) to **`<= 2,500` tokens** per agent by:

1. Decoupling both agents from Gentle-AI managed prompt injection (`installed_agents: []` in `~/.gentle-ai/state.json`) so `ai-workflow` becomes the sole source of truth for global context rules.
2. Absorbing the highest-value principles of Organic Driven Development (ODD) — the resume test, inline-by-default / motivated delegation, and explicit `Risk:` closure — into `GLOBAL_RULES.md` and its agent mirrors in `<= 15` lines.
3. Replacing Gentle-AI's verbose rules with repo-tracked, compact equivalents (`rules/persona-compact.md` and `rules/engram-compact.md`) synced idempotently via `ai-workflow sync-links`.
4. Preserving all non-prompt runtime assets untouched: Engram DB (`~/.engram/engram.db`), MCP servers (`engram`, `context7`, `codebase-memory`, `codegraph`), `~/.claude/settings.json` hooks and `permissions.deny`, and human-owned `gentle-ai review mode` state.

---

## 2. Assumptions & Preconditions

- `A1`: Existing global rules and `~/.gentle-ai/state.json` must be backed up to `~/.ai-setup-backup/<timestamp>-token-budget-reform/` before any mutation.
- `A2`: `gentle-ai review mode` (`enable|disable`) is strictly human-owned and must NOT be invoked; `rdd_mode` in `~/.gentle-ai/state.json` remains untouched so `tests/test_t0_rdd_env.sh` continues to pass.
- `A3`: `~/.claude/settings.json` (hooks, `permissions.deny`, `outputStyle`) and MCP configs (`~/.claude.json`, `~/.gemini/config/mcp_config.json`) are out of scope and remain untouched.
- `A4`: All existing `ai-workflow` suites (`bash tests/run_all.sh`) must remain green, with `verify_budgets.py` extended to guard the new total global-context budget.
- `A5`: Because this is a **Tier 3** change, a cross-vendor **Spec-Challenge** (`architect/spec-challenge`) is required before human `Status: Approved`, and a read-only cross-vendor **Adversarial Verification** is required post-build.

---

## 3. Acceptance Criteria (Deterministic & Falsifiable)

### `S1`: Compact ODD Principles Absorbed into `ai-workflow` Global Contract
- **`S1.1`:**
  - **Given:** `~/.config/ai-workflow/GLOBAL_RULES.md`, `rules/GEMINI.md`, and `rules/claude-workflow-block.md`.
  - **When:** `python3 tests/verify_budgets.py` and `python3 tests/validate_schemas.py` run.
  - **Then:**
    - Exit code is `0`.
    - `GLOBAL_RULES.md` includes the concise ODD principles: **Resume Test** (inline when understood, contained risk, and resumable from request + `git diff`), **Motivated Delegation** (inline by default; delegate only for parallelism, context budget, or high-risk verification), and **Risk Closure** (`Risk: none` or `Risk: <item> (<reason>)` across data, security, shared contracts, concurrency, delivery/env, or missing test coverage).
    - Each of `GLOBAL_RULES.md`, `rules/GEMINI.md`, and `rules/claude-workflow-block.md` stays `<= 60` lines and `<= 4,500` bytes (well within the `200` lines / `24,000` bytes cap), with zero prose duplication (`>= 50` chars) against any `SKILL.md`.

### `S2`: Repo-Tracked Compact Persona & Engram Rules
- **`S2.1`:**
  - **Given:** `~/.config/ai-workflow/rules/persona-compact.md` and `~/.config/ai-workflow/rules/engram-compact.md`.
  - **When:** Their byte and line counts are checked by `python3 tests/verify_budgets.py`.
  - **Then:**
    - `rules/persona-compact.md` is `<= 35` lines and `<= 1,800` bytes (~450 tokens), preserving: Senior Architect warm Rioplatense Spanish in chat only, English default for technical artifacts, short answers by default, one question at a time, verify before claiming, no `Co-Authored-By`.
    - `rules/engram-compact.md` is `<= 55` lines and `<= 3,000` bytes (~750 tokens), preserving: mandatory `mem_current_project` at session start, proactive `mem_save` (`What/Why/Where/Learned`), proactive `mem_search`, mandatory `mem_session_summary` at session close, and the 1-line delivery rule (saving to memory never replaces replying to the user).

### `S3`: Clean Decoupling & Sync for Antigravity and Claude Code
- **`S3.1` (Antigravity Global Context Budget):**
  - **Given:** `ai-workflow sync-links` has been executed after backing up `~/.gemini/config/rules/gentle-ai-*.md`.
  - **When:** Inspecting `~/.gemini/GEMINI.md` and all `*.md` files under `~/.gemini/config/rules/`.
  - **Then:**
    - Zero `gentle-ai-*.md` files remain in `~/.gemini/config/rules/`.
    - `~/.gemini/GEMINI.md` symlinks to `~/.config/ai-workflow/rules/GEMINI.md`.
    - `~/.gemini/config/rules/ai-workflow-01-persona.md` symlinks to `~/.config/ai-workflow/rules/persona-compact.md`.
    - `~/.gemini/config/rules/ai-workflow-02-engram.md` symlinks to `~/.config/ai-workflow/rules/engram-compact.md`.
    - Combined size of `~/.gemini/GEMINI.md` + all `~/.gemini/config/rules/*.md` is `<= 10,000` bytes (`<= 2,500` estimated tokens).
- **`S3.2` (Claude Code Global Context Budget):**
  - **Given:** `ai-workflow sync-links` has been executed after backing up `~/.claude/CLAUDE.md`.
  - **When:** Inspecting `~/.claude/CLAUDE.md`.
  - **Then:**
    - `~/.claude/CLAUDE.md` contains the `<!-- ai-workflow:start -->` ... `<!-- ai-workflow:end -->` block matching `rules/claude-workflow-block.md`, followed by managed compact persona and engram blocks (and zero Gentle-AI ODD/RDD/CodeGraph verbose blocks).
    - Total `~/.claude/CLAUDE.md` size is `<= 10,000` bytes (`<= 2,500` estimated tokens) and `<= 150` lines.
- **`S3.3` (Idempotent Sync & Backup):**
  - **Given:** Pre-reform files were backed up to `~/.ai-setup-backup/<timestamp>-token-budget-reform/`.
  - **When:** `ai-workflow sync-links` is run a second time.
  - **Then:** Exit code is `0` and stdout contains `STATUS: OK (0 changes)`.

### `S4`: Gentle-AI Decoupling Without Breaking Runtime Assets
- **`S4.1`:**
  - **Given:** `~/.gentle-ai/state.json` backed up prior to edit.
  - **When:** Inspecting `~/.gentle-ai/state.json`, `gentle-ai review mode status`, and `~/.claude/settings.json`.
  - **Then:**
    - `jq -r '.installed_agents | length' ~/.gentle-ai/state.json` outputs `0`.
    - `gentle-ai review mode status` still reports `receipt-driven development: on` (exit code `0`).
    - `~/.claude/settings.json` sha256 checksum is identical before and after the reform.
    - `~/.gemini/config/mcp_config.json` and `~/.claude.json` sha256 checksums are identical before and after the reform.

### `S5`: Full Regression Suite Green
- **`S5.1`:**
  - **Given:** All slices applied.
  - **When:** Running `bash tests/run_all.sh` inside `~/.config/ai-workflow/`.
  - **Then:** Exit code is `0` and stdout ends with `ALL SUITES PASSED (T0–T5)`.

---

## 4. Risks, Edge Cases & Failure Modes

- **Risk 1 (`tests/test_t1_prompts.sh` expectations on `sync-links`):** `test_t1_prompts.sh` tests `sync-links` preserving `<!-- gentle-ai:` blocks when markers are absent.
  - *Mitigation:* Keep `sync-links` backward-compatible for any pre-existing `<!-- gentle-ai:` content in isolated test fixtures, while adding managed markers/symlinks for the compact persona & engram rules.
- **Risk 2 (Accidental data loss on rollback):** Removing `gentle-ai-*.md` or rewriting `~/.claude/CLAUDE.md` without a snapshot would make rollback painful.
  - *Mitigation:* Mandatory timestamped backup of `~/.gemini/config/rules/`, `~/.claude/CLAUDE.md`, and `~/.gentle-ai/state.json` into `~/.ai-setup-backup/<timestamp>-token-budget-reform/` before any mutation.
- **Risk 3 (Prose duplication with `sdlc-studio` skills):** Adding ODD principles to `GLOBAL_RULES.md` could trip `validate_schemas.py`'s `>= 50`-char anti-duplication check against `SKILL.md` files.
  - *Mitigation:* Write concise, original phrasing in `GLOBAL_RULES.md` and run `python3 tests/validate_schemas.py` after every edit.
- **Risk 4 (Future `gentle-ai install` re-enabling agents):** Running `gentle-ai install` manually in the future could re-add agents.
  - *Mitigation:* Document in `AGENTS.md` / `handoff.md` that `ai-workflow` owns global rules; `verify_budgets.py` acts as an automated canary if verbose Gentle-AI blocks ever reappear.

---

## 5. Boundaries & Out of Scope

- **In Scope:**
  - `~/.config/ai-workflow/GLOBAL_RULES.md`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `rules/persona-compact.md`, `rules/engram-compact.md`
  - `~/.config/ai-workflow/bin/ai-workflow` (`sync-links` support for compact rule symlinks/blocks)
  - `~/.config/ai-workflow/tests/verify_budgets.py` and `tests/test_t1_prompts.sh`
  - `~/.gemini/config/rules/` (backup & replace `gentle-ai-*.md` with `ai-workflow-*.md` symlinks)
  - `~/.claude/CLAUDE.md` (backup & replace with compact `ai-workflow`-managed content)
  - `~/.gentle-ai/state.json` (backup & set `"installed_agents": []`)
- **Out of Scope:**
  - Modifying `~/.claude/settings.json`, `~/.claude.json`, or `~/.gemini/config/mcp_config.json`
  - Running `gentle-ai install`, `gentle-ai sync`, or `gentle-ai review mode enable|disable`
  - Uninstalling `engram`, `context7`, `codegraph`, or `gentle-ai` binaries
  - Pruning installed Antigravity plugins or skill frontmatters (can be a separate follow-up if desired)
