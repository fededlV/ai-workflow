# ADR 0013: Flexible Reviewer with Quota Failover

- **Date:** `2026-12-29`
- **Status:** `Accepted` (approved `2026-12-29` alongside `specs/031-flexible-reviewer`)
- **Related Specs:** `specs/031-flexible-reviewer/spec.md`
- **Supersedes (partially):** ADR 0008 (`docs/adr/0008-symmetric-orchestrator-and-autonomous-gates.md`), only the rule that the reviewer must come from the vendor that did not write the work (Decisions 1 and 2). Its gates, session ownership and loops stay.

---

## Context

ADR 0008 ties every review to one vendor: the one that did not write the work. When that vendor has no quota left, a challenge or audit fails and the spec waits for hours, although the author's own vendor could review it with a separate read-only process. Every review also used the most expensive model, and nothing recorded how many tokens it cost.

## Decision

- Prefer the vendor that is not the author, and make `--reviewer auto` the default. When that vendor has no quota, the author's vendor reviews instead. Only a used-up quota causes the switch; any other failure stops the review as before.
- Never replace a reviewer that was named explicitly.
- Read the remaining Gemini quota before the call, without tokens. Less than 5 % counts as used up, and an unknown quota does not cause a switch. For Claude, detect it from the failed call. `ai-delegate` reports it with exit `6`.
- Accept a same-vendor Spec-Challenge and a same-vendor Tier 2 audit, with a visible note. A same-vendor Tier 3 audit cannot close the spec until the human runs `ai-workflow review confirm <slug> --force-same-vendor`; the confirmation is stored in the receipt of that exact content.
- Choose cheaper models for Spec-Challenges and `medium` effort for Tier 2 audits. Tier 3 audits keep the strongest models. Record effort and tokens per run to check the result.

## Alternatives Considered

- **Keep the other vendor mandatory and wait for its quota:** rejected; it stops finished work for hours.
- **Always review with the author's vendor:** rejected; it gives up independence even when the other vendor is available.
- **Switch after any failure:** rejected; it would hide broken logins, timeouts and invalid output.
- **Accept a same-vendor Tier 3 audit without confirmation:** rejected; the human must know that a critical change had a less independent review.
- **Estimate quota from our own telemetry:** rejected; it does not see use outside `ai-delegate`.

## Consequences

- **Positive:** an empty quota at one vendor no longer stops a spec; reviews cost less, and their cost can be measured.
- **Negative / Tradeoffs:** a same-vendor review loses independence. Models of one vendor share training and blind spots, so they can miss the same defect. The reviewer still runs as a separate, read-only process without the author's conversation, but that does not replace a second vendor. The quota check and the error texts depend on third-party output, which `policies/tool-contracts.json` covers only in part.
