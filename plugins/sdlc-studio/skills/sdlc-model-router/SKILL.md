---
name: sdlc-model-router
description: Route tasks across the Asymmetric Model Ladder and execute cross-agent delegations via bin/ai-delegate with role-scoped permissions, sibling worktrees, and session persistence.
---

# SDLC Model Router & Symmetric Delegation

Use this skill to select builder, verifier, and orchestrator models by tier and delegate bounded work between `claude` and `gemini` (`agy`).

## 1. Asymmetric Model Ladder (`policies/model-routing.json`)

| Tier | Builder Model | Verifier Model | Orchestrator (Advisory) | Review Rule |
| :--- | :--- | :--- | :--- | :--- |
| **Tier 1** | `Gemini Helium` (`low`) / `Haiku 5.5` (`low`) | Local checks (`Helium medium` / `Haiku 5.5 medium` if escalated) | `Gemini Helium` / `Haiku 5.5` | Escalate to Tier 2 only if local checks fail |
| **Tier 2** | `Gemini 4 Neon` (`medium`) / `Sonnet 5.6` (`medium`) | Flagship (`Gemini 4 Carbon` `medium` / `Opus 5.6` `medium`) | `Orchestrator (Neon)` / `Sonnet 5.6` | Diff audit |
| **Tier 3** | `Gemini 4 Neon` (`high`) / `Opus 5.6` (`medium`) | Flagship (`Gemini 4 Carbon` `high` / `Opus 5.6` `high`) | `Orchestrator (Carbon)` / `Opus 5.6` | Spec-Challenge and diff audit, both mandatory |

- `architect/spec-challenge` has its own route in Tiers 2 and 3: `Gemini 4 Neon` `high` / `Sonnet 5.6` `high` (`prompt_routes`).
- `ai-workflow review` picks the vendor that is not the author first. `--reviewer auto` (default) moves to the author's vendor when the first has no quota; a named reviewer is never replaced.
- Specialists run on `Gemini 4 Carbon` `medium` / `Opus 5.6` `medium` in both tiers; `policies/review-specialists.json` picks at most two by path. `reviewer/finding-adjudication` runs at `high`, only for doubtful blocking findings.
- A same-vendor Tier 3 audit needs the human to run `ai-workflow review confirm <slug> --force-same-vendor`.
- `Gemini 4 Carbon` supports `low`, `medium`, and `high` (no `xhigh`); passing `--effort xhigh` on a Carbon route exits `2`.

## 2. Symmetric CLI Delegation (`bin/ai-delegate`)

- Invoke `ai-delegate <claude|gemini|agy> --prompt-id <role/task> --tier <1|2|3> [--spec <slug> --task <T#>] [--model <m>] [--effort <e>] [--worktree <name>] "<prompt>"`.
- Omitting `--model` with `--tier <1|2|3>` resolves default models automatically from `policies/model-routing.json` (explicit `--model` overrides policy; retired models fail fast with exit `2`). Exit `6` means the agent has no quota left.
- `reviewer/*` and `architect/*` enforce read-only modes (`--permission-mode plan` / `--mode plan`); `builder/*` and `qa/*` use edit-capable modes (`acceptEdits` / `accept-edits`).
- Never pass `--dangerously-skip-permissions` or `--yolo`.
- Sessions persist in `specs/<slug>/handoff.md` (`## Delegation Sessions`) for `--resume` / `--conversation` continuation and reset on model change.
- Clean up finished sibling worktrees via `ai-delegate --cleanup-worktree <name>`.
