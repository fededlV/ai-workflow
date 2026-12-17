---
name: sdlc-model-router
description: Route tasks across the Asymmetric Model Ladder and execute cross-agent delegations via bin/ai-delegate with role-scoped permissions, sibling worktrees, and session persistence.
---

# SDLC Model Router & Symmetric Delegation

Use this skill to select builder, verifier, and orchestrator models by tier and delegate bounded work between `claude` and `gemini` (`agy`).

## 1. Asymmetric Model Ladder (`policies/model-routing.json`)

| Tier | Builder Model | Verifier Model | Orchestrator (Advisory) | Cross-Vendor Rule |
| :--- | :--- | :--- | :--- | :--- |
| **Tier 1** | `Gemini 4 Hydrogen` (`low`) / `Sonnet 5.5` (`low`) | Local checks (`Hydrogen medium` / `Sonnet 5.5 medium` if escalated) | `Gemini 4 Hydrogen` / `Sonnet 5.5` | Escalate to Tier 2 only if local checks fail |
| **Tier 2** | `Gemini 4 Carbon` (`medium`) / `Sonnet 5.5` (`medium`) | Same-family flagship (`Gemini 4 Neon` `high` / `Opus 5.5` `high`) | `Orchestrator` / `Sonnet 5.5` | Cross vendor only when risk findings emerge |
| **Tier 3** | `Gemini 4 Carbon` (`high`) / `Sonnet 5.5` (`high`) | Opposite-vendor flagship (`Gemini 4 Neon` `high` / `Opus 5.5` `high`) | `Orchestrator` (`neon`) / `Opus 5.5` | Mandatory for both Spec-Challenge and diff audit |

## 2. Symmetric CLI Delegation (`bin/ai-delegate`)

- Invoke `ai-delegate <claude|gemini|agy> --prompt-id <role/task> --tier <1|2|3> [--spec <slug> --task <T#>] [--model <m>] [--effort <e>] [--worktree <name>] "<prompt>"`.
- Omitting `--model` with `--tier <1|2|3>` resolves default models automatically from `policies/model-routing.json` (explicit `--model` overrides policy; retired models fail fast with exit `2`).
- `reviewer/*` and `architect/*` enforce read-only modes (`--permission-mode plan` / `--mode plan`); `builder/*` and `qa/*` use edit-capable modes (`acceptEdits` / `accept-edits`).
- Never pass `--dangerously-skip-permissions` or `--yolo`.
- Sessions persist in `specs/<slug>/handoff.md` (`## Delegation Sessions`) for `--resume` / `--conversation` continuation and reset on model change.
- Clean up finished sibling worktrees via `ai-delegate --cleanup-worktree <name>`.
