# ADR 0011: Mechanical Anti-Hallucination for Specs, Evidence, Verdicts, and Phases

- **Date:** `2026-12-20`
- **Status:** `Accepted` (approved `2026-12-21` alongside `specs/026-mechanical-anti-hallucination`)
- **Related Specs:** `specs/026-mechanical-anti-hallucination/spec.md`
- **Updates:** `docs/adr/0007-claude-stop-review-gate.md`, `docs/adr/0008-symmetric-orchestrator-and-autonomous-gates.md` (delivers its deferred Phase 3, renumbered from Spec 024 to Spec 026)

---

## Context

Cross-vendor reviews (Specs 021–022) bind receipts to content hashes, but four inputs to that loop are still trusted text:

1. Spec structure is only checked by a paid Spec-Challenge round, which also counts toward the 3-round limit.
2. Audit evidence is a file the authoring agent assembles (`--evidence`); nothing proves the commands ran on the reviewed tree or passed.
3. The verdict is the reviewer's last line of prose. A `PASS` next to an unmet criterion or a Blocking finding is accepted, and nothing checks that every `S#` was assessed.
4. `Current Phase`, which drives the Stop gate, is edited by hand with no preconditions.

Both reviewer CLIs now return schema-constrained output in a top-level `structured_output` field (`claude 2.1.353`, `agy 1.6.1`, probed `2026-12-20`).

## Decision

Add four deterministic mechanisms, each spending `0` LLM tokens:

- **Spec lint** (`ai-workflow spec lint`, `bin/lib/spec_tools.py`): fixed structural rules `SL01`–`SL14` over the spec template. `review challenge` and `review audit` exit `8` without calling a reviewer while lint fails. The runner calls lint as a subprocess so the new module stays outside the protected Stop-gate import graph.
- **Runner-captured evidence** (`review audit --run-verify`): the runner reads `AGENTS.md` `## Commands` (bullet list or the template's verb table) from the Baseline Commit, checks each selected command with `hooks/pre-tool-guard.py`, runs them, refuses to call a reviewer on any failure (exit `8`) or if the tree changed, and sends the captured output. `--evidence` remains as an addition or fallback, and the receipt records which evidence was used.
- **Structured verdicts**: the runner passes `policies/review-verdict-{challenge,audit}.schema.json` through `ai-delegate --json-schema`, reads `structured_output`, and enforces semantics the schema cannot express: verdict/finding consistency and an exact per-`S#` criteria set taken from `spec lint --json`. Contradictory output is `REVIEW_VERDICT_INVALID` (exit `7`, no receipt).
- **Phase transitions** (`ai-workflow spec phase`): a transition table with preconditions (lint, approval, Tier 3 `READY` receipt, finished non-human tasks, current `PASS` audit). It edits only the `Current Phase` line and never approves a spec.

## Alternatives Considered

- **Keep parsing `REVIEW_VERDICT` with a JSON block appended to the prose:** rejected; still parses free text, and models omit or malform trailing blocks.
- **Text fallback when `structured_output` is missing:** rejected; it silently reopens the prose path. Failure is loud instead, and Spec 027 adds CLI contract checks.
- **Run `tasks.md` verification commands:** rejected for now; those commands are author-controlled and can change after approval. `AGENTS.md` at the baseline is human-owned and fixed for the audit.
- **Enforce phase edits in `hooks/pre-tool-guard.py`:** deferred; it touches the self-protected hook layer and is not needed for the gate to stay correct.

## Consequences

- **Positive:** broken specs and red builds never reach a reviewer; audit evidence is reproducible and bound to the reviewed tree; a reviewer cannot pass a change while reporting an unmet criterion; phases move only with their preconditions met.
- **Negative / Tradeoffs:** review runs depend on both CLIs keeping `--json-schema` and `structured_output`; `--run-verify` lengthens audits by the duration of the project's verification commands; commands run in a child process that the auto-mode classifier does not see (mitigated by the baseline source and the guard check); manual `Current Phase` edits remain possible.
