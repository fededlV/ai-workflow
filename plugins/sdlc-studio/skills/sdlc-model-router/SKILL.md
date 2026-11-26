---
name: sdlc-model-router
description: Route tasks across the Asymmetric Model Ladder and execute cross-agent delegations via bin/ai-delegate with role-scoped permissions, sibling worktrees, and session persistence.
---

# SDLC Model Router & Symmetric Delegation

Use this skill to select builder/verifier models by tier and delegate bounded work between `claude` and `gemini` (`agy`).

## 1. Asymmetric Model Ladder

| Tier | Builder Model | Verifier Model | Cross-Vendor Rule |
| :--- | :--- | :--- | :--- |
| **Tier 1** | Lightweight active model (`3.8 Flash` / `Hydrogen` / `Sonnet 5.5 --effort low`) | Local test suite + lint + diff bound (`<= 100` lines) | Escalate to Tier 2 only if local checks fail |
| **Tier 2** | Intermediate (`Hydrogen` / `Sonnet 5.5`) | Same-family flagship (`Argon` / `Opus 5.5`) | Cross vendor only when risk findings emerge |
| **Tier 3** | Intermediate or flagship builder | Opposite-vendor flagship (`adversarial-verifier`) | Mandatory for both Spec-Challenge and diff audit |

## 2. Symmetric CLI Delegation (`scripts/ai-delegate.sh` -> `bin/ai-delegate`)

- Invoke `ai-delegate <claude|gemini|agy> --prompt-id <role/task> --spec <slug> --task <T#> --model <m> [--effort <e>] [--worktree <name>] "<prompt>"`.
- `reviewer/*` and `architect/*` automatically enforce read-only modes (`--permission-mode plan` / `--mode plan`); `builder/*` and `qa/*` use edit-capable modes (`acceptEdits` / `accept-edits`).
- Never pass `--dangerously-skip-permissions` or `--yolo`.
- Sessions persist in `specs/<slug>/handoff.md` (`## Delegation Sessions`) for automatic `--resume` / `--conversation` continuation and reset automatically when the model changes.
- Clean up finished sibling worktrees via `ai-delegate --cleanup-worktree <name>`.
