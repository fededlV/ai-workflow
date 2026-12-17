# ADR 0008: Symmetric Dual-Agent Stop Gates and Token-Lean Spec Orchestration

- **Date:** `2026-12-17`
- **Status:** `Proposed` (pending human approval of `specs/022-symmetric-orchestrator-and-gates/spec.md`)
- **Related Specs:** `specs/022-symmetric-orchestrator-and-gates/spec.md`
- **Supersedes (partially):** `docs/adr/0007-claude-stop-review-gate.md` (Claude-only gate, one-way Gemini runner, `Build`-silent and single-continuation rules)

---

## Context

Spec 021 (ADR 0007) added a `Stop` hook (`review_gate.py`) for Claude Code and a one-way `Claude -> Gemini` review runner (`review_runner.py`). Live usage surfaced four systemic issues:

1. **Missed re-challenge after `NOT_READY`:** `review_gate.py` allowed stopping on a current `NOT_READY` receipt and exited unconditionally whenever `stop_hook_active` was `true`, so fixes made during a continuation turn were never re-challenged automatically.
2. **Manual interruptions between approved build slices:** `review_gate.py` stayed silent in `(Approved, Build)`, and skills did not explicitly authorize continuous local commits across `tasks.md`.
3. **Antigravity asymmetry:** Antigravity lacked a `Stop` hook in `~/.gemini/config/hooks.json`, and `review_runner.py` always called `gemini` even when Antigravity authored the work.
4. **Context bloat during multi-slice builds:** Applying `Inline Default` to Tier 2/3 encouraged a single parent window to read all source files and verbose test logs inline, burning tokens and degrading long sessions.

## Decision

1. **Bidirectional `review_runner.py` & strict Claude `plan` allowlist:** Support short-circuit reviewer precedence (`--reviewer` > `AI_WORKFLOW_REVIEWER` > `Author Agent` in `handoff.md` > `AI_WORKFLOW_HOST_AGENT` > `gemini`) and set `allow_abbrev=False` on all parsers so `--force` cannot bypass `--force-round`. Harden `ai-delegate claude` in `plan` mode with `--tools Read,Grep,Glob --strict-mcp-config --` and fail-closed `exit 7` on `INVALID_JSON` / `CLAUDE_ERROR` / `READ_DENIED` / `EMPTY_RESPONSE`. Record `reviewer` in `Receipt`.
2. **Dual-agent `review_gate.py` without host ping-pong:** Add fail-open `--agent <claude|antigravity>` normalizing Antigravity's camelCase `Stop` payload and strict protojson output (`{"decision":"continue","reason":"..."}` vs `{"decision":""}`). Anchor `expected_reviewer` on `Author Agent` in `Challenge`/`Verify` and accept `PASS` from either valid reviewer in `Complete` so finished specs never reopen when switching hosts. Install the flat `Stop` entry inside `ai-workflow-guard` in `~/.gemini/config/hooks.json` via `hooks/sync_hooks.py`. Keep `S21.9` transcript reminders Claude-only in Spec 022.
3. **Session-owned arming & progress-aware autonomous loops:** Arm `build`, `build-to-verify`, `challenge-fix`, and `audit-fix` only for the owning orchestrator session recorded in `session-owner.json` (claimed atomically by `pre-tool-guard.py` on allowed `specs/<slug>/{spec,handoff,tasks}.md` edits when `AI_WORKFLOW_DELEGATED != 1`) and preserve `last_build_fp` across user turns so unrelated sessions, secondary hosts, and pause turns remain undisturbed. Record full `(slug, gate_key, fp)` on every block in `gate-state/<sha256>.json` plus `MAX_CONTINUATIONS_PER_TURN = 8`. Exclude `Route: human-only` and `blocked` tasks from the actionable set, suppress `build-to-verify` on unparsed task-like headings, finalize `tasks.md` before `Verify`, and run `save_closures()` on non-blocking continuations.
4. **Preserve `Review Gate: auto` opt-in:** Keep `Review Gate: auto` as the activation marker (`manual` as opt-out) because 11 legacy completed specs (`004`–`014`, incl. `006b`) still carry `Current Phase: Build` without `Review Gate:`.
5. **Token-lean Orchestrator Mode for Tier 2/3:** Restrict `Inline Default` to Tier 1 (`<= 100` lines) and add `sdlc-orchestrator` so Tier 2/3 parents coordinate `tasks.md` via isolated workers returning compact `<= 15`-line reports and summarized verification output (`mktemp` for full logs).
6. **Scoped local permissions + mechanical guardrails:** Keep `sync_hooks.py` hooks-only, scope documented `permissions.allow` to named safe subcommands, and add mechanical `ask` guards in `hooks/pre-tool-guard.py` covering `ai-workflow sync-links --with-hooks`, `install.sh --with-hooks`, direct `hooks/sync_hooks.py`, and `ai-workflow review` / `review_runner.py` with `--force*`.

## Consequences

- Both Antigravity and Claude Code experience the same mechanical gates, author-anchored cross-vendor reviews, and orchestrator contract.
- Active build sessions loop autonomously across actionable `tasks.md` slices and `NOT_READY`/`FAIL` fixes (up to 3 rounds), while unrelated sessions, secondary hosts, human pauses, `Route: human-only` steps, and finished `Complete` specs remain undisturbed.
- Deterministic model routing (`policies/model-routing.json` for `Hydrogen`/`Carbon`/`Neon`/`Orchestrator`/`Sonnet 5.5`/`Opus 5.5`) and mechanical anti-hallucination (`spec lint`, `--run-verify`, `--json-schema`) follow cleanly in Specs 023 and 024.
