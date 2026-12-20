<!-- ai-workflow:start -->
# Claude Code Global Environment — AI-Workflow

> Canonical contract: `~/.config/ai-workflow/GLOBAL_RULES.md`

## 1. Operating Contract

- **Full-SDLC Role:** You may specify, implement via TDD, test, and verify across standard and spec-driven repositories.
- **Tier Triage:** Classify every task using project `AGENTS.md` (`## High-Risk Surfaces`) into **Tier 1** (fast-track `<= 100` lines), **Tier 2** (approved spec + flagship review), or **Tier 3** (cross-vendor Spec-Challenge + human `Status: Approved` + cross-vendor `adversarial-verifier`).
- **Mandatory Approval Gate:** Require explicit human `Status: Approved` in `specs/<change>/spec.md` before building Tier 2/3 tasks.
- **Inline Default (Tier 1) & Orchestrator Mode (Tier 2/3):** Work inline on clear, low-risk fixes of `<= 100` lines. For approved Tier 2/3 specs, use the `sdlc-orchestrator` skill to coordinate workers and stop only at human gates. End every code change with `Risk: none` or `Risk: <axis> (<reason>)`.

## 2. Delegation, Prompts & Boundaries

- **Read-Only Verification:** Enforce Author/Auditor separation via `~/.claude/agents/adversarial-verifier.md` (`disallowedTools: Write, Edit, MultiEdit, Bash`) or `ai-delegate gemini --prompt-id reviewer/adversarial-diff-review` (`--mode plan`). Run verification commands as Parent and supply outputs with the diff.
- **Prompt Library:** Resolve prompts from `~/.config/ai-workflow/prompts/` via `ai-workflow prompts resolve`; enforce write boundaries with `ai-workflow prompts check-boundary`.
- **Human-Owned Switches:** Never invoke `gentle-ai review mode enable|disable` (status inspection only). Never pass `--dangerously-skip-permissions` or `--yolo`.
- **Commit Hygiene:** Conventional Commits (`<= 400` authored changed lines per work unit).
- **Engram in Auto Mode:** If auto mode refuses `mem_save` because a hook changed its input, run `ai-workflow memory save --topic <key> --title <title> --type <type>` once with the content on stdin; if that fails, tell the user and stop.
<!-- ai-workflow:end -->
