# Task Breakdown: `token-budget-reform`

- **Change ID:** `token-budget-reform`
- **Tier:** `Tier 3 (Critical)`
- **Spec:** `specs/token-budget-reform/spec.md`
- **Status:** `In Progress`

---

## Vertical Slices (Bottom-Up, `<= 400` authored lines each)

### `T1` — Author Compact Rules & Absorb ODD Principles (`S1`, `S2`)
- **Scope:**
  - Update `GLOBAL_RULES.md`, `rules/GEMINI.md`, and `rules/claude-workflow-block.md` with compact ODD principles (Resume Test, Motivated Delegation, `Risk:` closure).
  - Create `rules/persona-compact.md` (`<= 35` lines, `<= 1,800` B) and `rules/engram-compact.md` (`<= 55` lines, `<= 3,000` B).
- **Risk Tier:** `High` (touches `GLOBAL_RULES.md`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`).
- **Verification:**
  - `python3 tests/validate_schemas.py`
  - `python3 tests/verify_budgets.py`
- **Commit:** `feat(rules): absorb compact ODD principles and add compact persona/engram rules`

### `T2` — Extend `ai-workflow sync-links` & Budget Verifier (`S2`, `S3`, `S5`)
- **Scope:**
  - Update `bin/ai-workflow` (`cmd_sync_links`) to idempotently symlink `rules/persona-compact.md` -> `~/.gemini/config/rules/ai-workflow-01-persona.md` and `rules/engram-compact.md` -> `~/.gemini/config/rules/ai-workflow-02-engram.md`, and manage the compact persona/engram sections in `~/.claude/CLAUDE.md` while keeping `test_t1_prompts.sh` backward-compatible.
  - Extend `tests/verify_budgets.py` to enforce the `<= 10,000` B total global-context cap for Antigravity and Claude Code and the per-file caps for `persona-compact.md` and `engram-compact.md`.
  - Add/update focused tests in `tests/test_t1_prompts.sh` (RED first, then GREEN).
- **Risk Tier:** `High` (touches `bin/ai-workflow`).
- **Verification:**
  - `bash -n bin/ai-workflow`
  - `bash tests/test_t1_prompts.sh`
  - `python3 tests/verify_budgets.py`
- **Commit:** `feat(sync): manage compact persona and engram rules with total budget guards`

### `T3` — Backup, Apply Decoupling, & Verify Runtime State (`S3`, `S4`, `S5`)
- **Scope:**
  - Record sha256 checksums of `~/.claude/settings.json`, `~/.claude.json`, `~/.gemini/config/mcp_config.json`.
  - Create timestamped backup under `~/.ai-setup-backup/<timestamp>-token-budget-reform/` containing `~/.gemini/config/rules/`, `~/.claude/CLAUDE.md`, and `~/.gentle-ai/state.json`.
  - Remove `gentle-ai-*.md` from `~/.gemini/config/rules/`, replace `~/.claude/CLAUDE.md` with compact managed output via `ai-workflow sync-links --force-backup`, and set `"installed_agents": []` in `~/.gentle-ai/state.json`.
  - Verify idempotency (`ai-workflow sync-links` -> `0 changes`), untouched MCP/settings checksums, and full suite (`bash tests/run_all.sh`).
- **Risk Tier:** `High` (touches `~/.gemini/config/rules/`, `~/.claude/CLAUDE.md`, `~/.gentle-ai/state.json`).
- **Verification:**
  - `ai-workflow sync-links` (second run: `STATUS: OK (0 changes)`)
  - `jq -r '.installed_agents | length' ~/.gentle-ai/state.json` (`0`)
  - `bash tests/run_all.sh` (`ALL SUITES PASSED (T0–T5)`)
- **Commit:** `chore(env): record token-budget-reform verification in handoff` (non-repo `$HOME` mutations verified via backup + checksums).

### `T4` — Cross-Vendor Adversarial Verification (Tier 3 Gate)
- **Scope:**
  - Run full verification commands as Parent and hand diff + outputs to read-only cross-vendor verifier (`ai-delegate claude --prompt-id reviewer/adversarial-diff-review` in `--permission-mode plan`).
  - Record verdict and evidence in `specs/token-budget-reform/handoff.md`.
- **Risk Tier:** `Read-Only Audit`.
