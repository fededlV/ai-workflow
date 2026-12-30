# Project Agent Rules (`AGENTS.md` — `ai-workflow`)

> This repository (`~/.config/ai-workflow/`) is the canonical source for global AI workflow rules, project templates, the versioned prompt library (`prompts/`), and automated verification tests for the multi-agent development environment (`Antigravity` + `Claude Code` + `Gentle-AI`).

## Commands

All verification commands below use tools verified on this machine (`bash` 5.3, `python3` 3.14, `jq` 1.8, `git` 2.53):

- **Install / Setup:** `git status --short`
- **Test (All):** `bash tests/run_all.sh`
- **Test (Single / Focused):** `bash <path-to-test-script.sh>`
- **Typecheck / Schema Check:** `python3 tests/validate_schemas.py`
- **Lint / Format Check:** `bash -n install.sh && bash -n ~/.local/bin/ai-workflow && (test ! -f ~/.local/bin/ai-delegate || bash -n ~/.local/bin/ai-delegate)`
- **Build / Verify Budgets:** `python3 tests/verify_budgets.py`

## High-Risk Surfaces

Touching **any** path or domain below automatically classifies the change as **Tier 3 (Critical)**:

- `GLOBAL_RULES.md`, `rules/GEMINI.md` (`~/.gemini/GEMINI.md`), `rules/claude-workflow-block.md` (`~/.claude/CLAUDE.md`), `rules/codebase-memory-compact.md` (Global agent behavioral contracts and security boundaries)
- `install.sh` (Portable root installer writing managed symlinks and opt-in hooks into `$HOME`)
- `bin/ai-delegate` (`~/.local/bin/ai-delegate`), `bin/ai-workflow` (`~/.local/bin/ai-workflow`), `bin/project-bootstrap` (`~/.local/bin/project-bootstrap`) (Executable CLI entrypoints and cross-agent delegation bridges)
- `~/.gentle-ai/state.json` and Gentle-AI RDD runtime registration (`gentle-ai install` / `gentle-ai sync` / `gentle-ai review`)
- `~/.gemini/config/mcp_config.json`, `~/.gemini/config/hooks.json`, `~/.claude/settings.json` (MCP server configurations, lifecycle hooks, permissions, and deny lists)
- `hooks/**` (Dual-agent mechanical enforcement guards and git/CI hook scripts)
- `bin/lib/review_gate.py`, `bin/lib/review_runner.py`, `bin/lib/engram_sync.py`, `bin/lib/secret_scan.py`, `bin/lib/codebase_memory_migrate.py` (Dual-agent `Stop` review gate, migration engine, and the modules they import)
- `policies/**` (Role-permission matrix and MCP allowlist security policies)
- `plugins/sdlc-studio/plugin.json` (`~/.gemini/config/plugins/sdlc-studio/plugin.json`) and `plugins/sdlc-studio/agents/*.md` (Plugin manifest and subagent permission boundaries)

## Structure

- `GLOBAL_RULES.md`: Universal engineering principles and Tier 1/2/3 governance (`<= 200` lines, `<= 24000` bytes)
- `rules/`: Canonical workflow rule blocks (`rules/GEMINI.md`, `rules/claude-workflow-block.md`) synced via `ai-workflow sync-links`
- `bin/`: Repo-tracked CLI scripts (`ai-workflow`, `ai-delegate`, `project-bootstrap`) symlinked into `~/.local/bin/`
- `plugins/sdlc-studio/`: Repo-tracked plugin manifest, `adversarial-verifier` subagent, and 10 SDLC skills symlinked to Antigravity and Claude Code
- `prompts/`: Self-optimizing versioned prompt library (`prompts/<role>/<task>.md`)
- `templates/`: Project bootstrap templates (`AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `GLOSSARY.md`, `docs/adr/`, `specs/_template/`)
- `specs/`: Change specifications (`specs/<change>/{spec.md,tasks.md,handoff.md}`)
- `docs/adr/`: Architectural Decision Records (`NNNN-<slug>.md`)
- `tests/`: Automated TDD test suite (`run_all.sh`, `test_*.sh`, `validate_schemas.py`, `verify_budgets.py`)
- `GLOSSARY.md`: Ubiquitous domain language for the multi-agent SDLC workflow

## Boundaries

- **Always:**
  - Require `specs/<change>/spec.md` with `Status: Approved` before executing Tier 2/3 implementation tasks.
  - Keep `GLOBAL_RULES.md`, `rules/GEMINI.md` (`~/.gemini/GEMINI.md`), and the workflow header block (`<!-- ai-workflow:start -->` ... `<!-- ai-workflow:end -->`) in `~/.claude/CLAUDE.md` (`rules/claude-workflow-block.md`) each under `200` lines and `24,000` bytes.
  - Ensure zero prose duplication (`>= 50` chars) between `GLOBAL_RULES.md` and any `SKILL.md`.
- **Ask First:**
  - Running `gentle-ai install` or `gentle-ai sync`, or modifying `~/.gentle-ai/state.json`.
  - Modifying `~/.claude/settings.json` or `~/.gemini/config/mcp_config.json`.
- **Never:**
  - Run live `install.sh` against the real `$HOME` from an agent (agents may only run `install.sh` with `--dry-run` or with `HOME` pointed at an isolated throwaway directory).
  - Perform a live `ai-workflow migrate-codebase-memory --apply` against real `$HOME` that passes the guard (only `--dry-run`, throwaway-`HOME` `--apply`, or live-guard refusal tests with `--binary <nonexistent>` and a temporary `--backup-dir` are permitted).
  - Run `gentle-ai review mode enable|disable` from an agent (the RDD switch is strictly human-owned).
  - Allow auto-optimization (`Prompt Retro`) to write outside `~/.config/ai-workflow/prompts/`.
  - Allow a reviewer/verifier subagent to mutate source files.
