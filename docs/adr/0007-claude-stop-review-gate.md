# ADR 0007: Claude Stop Hook as Review Gate, Not Reviewer

- **Date:** `2026-12-15`
- **Status:** `Accepted` (by `fede`, `2026-12-15`, through the approval of `specs/021`)
- **Related Specs:** `specs/021-automated-review-gates-and-engram-sync/spec.md`
- **Partially superseded by:** `docs/adr/0008-symmetric-orchestrator-and-autonomous-gates.md`

---

## Context

The cross-vendor Spec-Challenge, the post-build audit, and Engram saves were prose rules, so they depended on an agent remembering them. Claude Code hooks can enforce them, but a review takes minutes, needs test output from the parent session, and produces findings that Claude and the human must see.

## Decision

1. A fast `Stop` hook checks local state and, when a review is due, blocks the stop with the exact command to run. It never calls a model or the network.
2. A separate command, `ai-workflow review`, calls Gemini through `ai-delegate` and writes a receipt bound to the SHA-256 of the reviewed content.
3. The gate and Engram saves fail open. Verdict parsing and receipts fail closed.
4. Gating is opt-in per spec (`Review Gate: auto`). Human approval stays manual.

## Alternatives Considered

- **Call Gemini from the hook:** rejected. It would block or outlive the session, and it has no test evidence.
- **Async hook that wakes Claude:** rejected. Results are lost when the session ends, and failures are hard to see.
- **Gate every approved spec:** rejected. It would reopen specs finished before this change.
- **Commit the receipts:** rejected. They would change the diff they certify. The verdict is recorded in `handoff.md` instead.

## Consequences

- The gate depends on `Current Phase` being updated. If an agent never leaves `Build`, the gate stays silent.
- Receipts are local and are not proof for CI. A server-side gate would need its own review.
- Antigravity has no equivalent gate yet, but can use the same commands.
