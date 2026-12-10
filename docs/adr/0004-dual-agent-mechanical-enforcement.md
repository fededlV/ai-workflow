# ADR 0004: Dual-Agent Mechanical Enforcement Architecture (Hooks, Pre-Commit & CI)

- **Date:** `2026-11-27`
- **Status:** `Accepted` (by `fede`, `2026-11-27`)
- **Related IDs:** `A-04`, `P-08`, `D-03`, `D-04`
- **Related Specs:** `specs/003-mechanical-enforcement-and-hooks/spec.md`

---

## Context

In `ai-workflow` v2.5, critical invariants live only as prose in `GLOBAL_RULES.md`:
- No `--yolo` or `--dangerously-skip-permissions`.
- No `git push` or production deploy without human authorization.
- No Tier 2/3 implementation without `specs/<change>/spec.md` containing `Status: Approved`.
- Slices `<= 400` authored changed lines, Conventional Commits, no `Co-Authored-By`, no committed secrets.

Prose rules can be overlooked by any LLM under context pressure. Baseline verification (`00-baseline.md`) confirmed that **both** agents natively support lifecycle hooks:
- **Claude Code:** `~/.claude/settings.json` (`PreToolUse`, `PostToolUse`, `Stop`, etc.).
- **Antigravity:** `~/.gemini/config/hooks.json` and workspace `.agents/hooks.json` (`PreToolUse`, `PostToolUse`, `SessionStart`, `PreInvocation`, `PostInvocation`, `Stop` — verified in `agy-customizations/docs/hooks.md`).

## Decision

Implement a **4-layer defense-in-depth enforcement stack** backed by **shared, agent-agnostic scripts** in `~/.config/ai-workflow/hooks/`:

1. **Layer 1 — Shared Agent `PreToolUse` Guards (`hooks/pre-tool-guard.py`):**
   - Invoked by thin adapters in both Claude Code (`settings.json` `PreToolUse`, exit `0` + `hookSpecificOutput.permissionDecision: "deny"|"ask"|"allow"`) and Antigravity (`~/.gemini/config/hooks.json` as an isolated named set `"ai-workflow-guard"` with matcher `"*"`, exit `0` + `{"decision": "deny"|"ask"|"allow", "reason": "..."}` per `agy-customizations/docs/hooks.md:183-219`, preserving existing sets like `"orca-status"`).
   - Blocks forbidden flags (`--yolo`, `--dangerously-skip-permissions`), `tofu apply|destroy` / `terraform apply|destroy`, `gentle-ai review mode enable|disable`, and self-tampering edits to hook/guard files (via file tools or Bash `sed -i`); returns `"ask"` for `git push`; warns/blocks edits to `High-Risk Surfaces` when no matching `Status: Approved` spec is active.
   - Supports configurable mode via `AI_WORKFLOW_ENFORCE=off|warn|block` (environment-only; inline command prefixes like `AI_WORKFLOW_ENFORCE=off tofu apply` are still denied). **Decision recorded (OQ-5, `fede`, 2026-11-27):** hard safety rules block immediately; spec and diff-size gates warn for 1 week / pilot, then block.
2. **Layer 2 — Git Hooks (`lefthook` opt-in template + standalone `hooks/commit-guard.sh`):**
   - `commit-msg`: Conventional Commits (exempting merge/revert/`fixup!`) + reject `Co-Authored-By` AI trailers.
   - `pre-commit`: staged diff authored-line guard (`<= 400` lines excluding lockfiles/generated files). *(Secret scanning & SAST are delivered separately in `specs/006`.)*
3. **Layer 3 — CI Gate Template (server-side in target repos with CI):**
   - Provides reusable CI verification (`hooks/ci-spec-gate.py`) requiring Tier 2/3 PRs touching `High-Risk Surfaces` to reference a matching `Status: Approved` spec. *(Note: `~/.config/ai-workflow` itself has no `.github/` CI yet; Layer 3 is shipped as a template for target repos.)*
4. **Layer 4 — Minimal Prose Contract (`GLOBAL_RULES.md`):**
   - Only rules that cannot be mechanically checked remain as concise prose; `+0` bytes hard cap on global rules.

## Alternatives Considered

- **Claude-only hooks + prose-only Antigravity:** Unnecessary now that Antigravity's native `hooks.json` `PreToolUse` is confirmed.
- **Python `pre-commit` framework vs `lefthook`:** `lefthook` is a single fast Go binary with native parallel execution and zero Python venv overhead per repo; `pre-commit` remains a documented fallback for Python-only repos.

## Consequences

- **Positive:** Eliminates reliance on LLM compliance for hard safety boundaries across **both** agents; enables trimming redundant prose from `GLOBAL_RULES.md`.
- **Negative / Tradeoffs:** Hook scripts must be fast (`< 150ms`), strictly fail-safe (hard safety rules fail-closed on raw command text even on malformed JSON; spec/size gates fail-open with stderr warning), and thoroughly tested in `tests/` for both Claude Code and Antigravity payload schemas (exact Antigravity `PreToolUse` stdin JSON schema verified in `003:T1`).

## Amendment (`2026-12-09` — `specs/018-v3.2-release-and-coauthor-policy`)

- **Change:** Removed the AI `Co-Authored-By` trailer rejection from `hooks/commit-guard.sh` (`commit-msg`) and the corresponding prose clauses in `GLOBAL_RULES.md`, `rules/*`, `templates/AGENTS.md`, `sdlc-tdd-builder/SKILL.md`, and `docs/enforcement-matrix.md`.
- **Retained:** `commit-guard.sh` continues to enforce Conventional Commits (with `Merge`, `Revert`, `fixup!`, and `squash!` exemptions) and the `<= 400` authored changed lines `pre-commit` cap.
