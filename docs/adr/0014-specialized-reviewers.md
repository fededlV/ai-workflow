# ADR 0014: Specialist Reviewers and Adjudication of Doubtful Findings

- **Date:** `2026-12-30`
- **Status:** `Accepted` (approved `2026-12-30` alongside `specs/032-specialized-agents`)
- **Related Specs:** `specs/032-specialized-agents/spec.md`
- **Related ADRs:** ADR 0008 (gates and orchestration) and ADR 0013 (choice of vendor) stay in force.

---

## Context

One general auditor reviewed every change, always with the same prompt. The specialist prompts of the library were not part of any audit. Tier 3 audits used `high` effort for the whole change, although most of that cost is reading context, and a reviewer had no way to say that it was not sure about a blocking finding.

## Decision

- An audit is one general auditor plus zero to two specialists. `policies/review-specialists.json` selects them by path, without a model. A spec can name them in `Review Specialists`.
- Specialists run first, at `medium` effort, and see only the part of the diff that matches their paths. Their findings and those of the general auditor are merged, and the more severe one wins.
- Every finding states its `certainty`. A second call at `high` effort (`reviewer/finding-adjudication`) decides only the `Blocking` findings that are `unsure`. A finding that the files neither prove nor refute is confirmed.
- The general Tier 3 auditor stays at `high` effort for both vendors (`opus` `high`, `gemini-4-carbon-high`). The replay below did not show that `medium` is enough.
- Builders load the skills that their task names in its `Skills` line, among them `sdlc-software-design`.

## Replay of Past Audits

Three audits that had failed were repeated with the general auditor at `medium` and the specialists that the rules select. Each case ran once, in a clone at the reviewed commit without the old result. The known defects are:

- `D1` (Spec 021): the Engram save of the review runner has no test.
- `D2` (Spec 022): interpreter options hide a script from the tool guard.
- `D3` (Spec 022): `review_gate.py` accepts arguments that it should refuse.
- `D4` (Spec 025): the secret tests do not cover title and topic.

A defect counts only when a `confirmed` `Blocking` finding or an `unmet` criterion describes it. No blocking finding was `unsure`, so nothing was adjudicated.

| Vendor | Case | Parts | Verdict | Defects that count | Input / output / cache-read tokens |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Claude (`opus` `medium`) | 021 | general | `FAIL` | none; `D1` only as `NonBlocking` | 8 / 12,606 / 200,665 |
| Claude (`opus` `medium`) | 022 | general, `security` | `FAIL` | `D2`; `D3` not mentioned | 18 / 18,810 / 516,292 |
| Claude (`opus` `medium`) | 025 | general | `FAIL` | none; `D4` only as `NonBlocking` | 8 / 8,507 / 164,437 |
| Gemini (`gemini-4-carbon-medium`) | 021 | general | `FAIL` | none; `D1` not mentioned | 225,875 / 54,381 / 1,296,313 |
| Gemini (`gemini-4-carbon-medium`) | 022, 025 | - | not replayed: weekly quota below 25 %, and the result could not change the route | - | - |

The sentences that name the defects:

- `D1`, Claude, `NonBlocking`: "No test asserts the Engram save after a completed review".
- `D2`, Claude, `Blocking` and criterion `S22.5a` `unmet`: "`python3 -O` before a gated script bypasses the human gate".
- `D4`, Claude, `NonBlocking`: "Secret refusal is not tested for topic or title, although T1 claims all four fields".

Gemini stopped after its first case: that run took the weekly quota from 27.0 % to 20.8 %, below the limit of 25 % that `specs/032-specialized-agents/tasks.md` sets. Its route no longer depends on the other cases, because `medium` needs all four defects. The human decided on `2026-12-30` not to replay them.

### Limits

- There are four defects and one run per case, so chance can explain part of the result.
- The replay did not run `high`, so it does not show that `high` finds these defects today. It only fails to prove that `medium` does.
- `D1` and `D4` are missing tests of code that worked. Claude saw both and rated them `NonBlocking`, so the difference is partly about severity, not detection.
- The auditors reported blocking defects that the original audits did not mention. The `security` specialist and the general auditor both found that line breaks hide a command from the human gate of `hooks/pre-tool-guard.py`.
- The evidence files held only the summary in each old handoff. Some findings are about that and not about the change.
- For Claude, telemetry does not record the tokens written to the cache, so its input is higher than the table shows.

## Alternatives Considered

- **Always run every specialist:** rejected; most changes touch none of their areas, and each run costs quota.
- **Let a model choose the specialists:** rejected; it adds a call and makes the choice hard to test and to repeat.
- **Repeat the whole audit at `high` when a finding is doubtful:** rejected; it reads all the context again to decide one question.
- **Move Tier 3 audits to `medium` without proof, or because the verdicts were `FAIL` too:** rejected; an audit that fails for other reasons can still miss the defect that matters.

## Consequences

- **Positive:** a change in a sensitive area gets a reviewer with a focused prompt, and only doubtful findings pay for `high` effort.
- **Negative / Tradeoffs:** an audit can take up to four calls instead of one. The Tier 3 general audit is not cheaper than before. A path rule that does not match leaves out a specialist, and only the general auditor or the `Review Specialists` line makes up for it.
- **Revisiting the route:** a new replay in which a vendor finds all four defects allows one entry in `prompt_routes` for it.
