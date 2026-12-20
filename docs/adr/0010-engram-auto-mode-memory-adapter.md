# ADR 0010: CLI Memory Adapter for Engram Saves Under Claude Code Auto Mode

- **Date:** `2026-12-20`
- **Status:** `Accepted` (approved `2026-12-20` alongside `specs/025-engram-auto-mode-memory-adapter`)
- **Related Specs:** `specs/025-engram-auto-mode-memory-adapter/spec.md`
- **Updates:** `docs/adr/0007-claude-stop-review-gate.md` (Stop gate memory reminder now names a fallback route)

---

## Context

The `engram@engram` Claude Code plugin registers a `PreToolUse` hook on every mutating `mcp__engram__*` tool. The hook always returns `updatedInput` to inject `session_id`. Claude Code auto mode reviews a tool call before hooks run; when a hook changes the input afterwards, the classifier gives no verdict and the call is refused. As a result, `mem_save` never succeeds in auto mode, even though the user's Engram protocol requires proactive saves. Reproduced on `2026-12-20` (`engram 3.7.2`, plugin `0.1.16`, Claude Code `2.1.353`).

## Decision

Add `ai-workflow memory save`, a CLI adapter that reads content from stdin and calls `engram save` through `bin/lib/engram_sync.py`:

- Same secret guard (`secret_scan.scan_text`) as closure saves, run before any process is spawned.
- Strict exit codes (`0` saved, `2` invalid input, `3` secret refused, `4` engram failure, `5` disabled) so agents can report failures, unlike the fail-open closure path.
- Type allowlist and topic pattern, because Engram itself accepts any `--type`.
- Named once in `rules/claude-workflow-block.md` and in the Stop gate reminder as the single fallback when `mem_save` is refused because a hook changed its input; agents do not retry beyond it.
- The Stop gate counts adapter calls as saves.

## Alternatives Considered

1. **Disable the `engram@engram` plugin.** Rejected: also removes session-start context loading, compaction recovery, and passive capture.
2. **Patch or override the plugin hook locally.** Rejected: plugin cache files are overwritten on update, and editing third-party hooks is out of this repository's ownership.
3. **Only add `mcp__engram__mem_save` to `permissions.allow`.** Not relied on: whether an allow rule bypasses the no-verdict refusal is unverified. Spec 025 `S25.6` probes it as a human-only step; the adapter ships regardless.
4. **Call `engram save` directly from agents.** Rejected: skips the secret guard, type validation, and a stable contract the Stop gate can recognize.

## Consequences

- Auto-mode sessions can persist memories again through an ordinary, classifier-reviewed `Bash` call.
- CLI saves lose the Claude `session_id` binding; topic upserts and project scoping are unaffected.
- Content appears in the `engram` process argv during the call (already true for closure saves); bounded to `8000` characters and secret-scanned.
- If upstream stops rewriting input, the adapter remains a harmless fallback.
