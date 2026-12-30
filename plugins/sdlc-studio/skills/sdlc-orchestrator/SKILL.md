---
name: sdlc-orchestrator
description: Coordinate an approved Tier 2 or Tier 3 spec from tasks.md to a passing audit, dispatching isolated workers with compact reports and stopping only at the human gates.
---

# SDLC Orchestrator

Use this skill to build a Tier 2 or Tier 3 spec that has `Status: Approved`. Tier 1 fixes do not need it.

## 1. Role

- Set `Author Agent` in `handoff.md` to the agent that writes the code (`claude` or `antigravity`). Reviews prefer the vendor that did not write it.
- Own `tasks.md`, `handoff.md`, commits and reviews. Edit them yourself, so that the `Stop` gate knows which session owns the spec.
- Keep the main context small: read the parts of a file you need, and never paste whole files or the logs of passing tests.

## 2. Dispatch Workers

- Use one builder per task. Give it the `T#`, the `S#` criteria it covers, its target files, its verification command and its `Skills` line, if any.
- Isolate it: use `ai-delegate <agent> --prompt-id builder/tdd-slice --spec <slug> --task <T#> --worktree <name>`, or a subagent.
- Run tasks in parallel only when they share no files and no dependency.
- Work on the task yourself when the `Route` says `inline`, or when the user or the host does not allow subagents.

Ask every worker for a report of at most 15 lines:

1. Task ID, and commit or diff summary.
2. Files changed.
3. Verification command, exit code and a one-line result. The full log stays in a file created with `mktemp`.
4. `Risk:` line.

Check the diff and run the verification command before you accept a report.

## 3. Keep Going

1. Take the next task that is not done, `blocked` or `human-only`. Commit each slice locally and mark it `[x] done`.
2. Continue with the next task without asking for permission. If the user asks to pause or asks something else, answer and stop.
3. When only `human-only` tasks remain, commit the final `tasks.md` **before** you run `ai-workflow spec phase <slug> Verify`. A later edit makes the audit stale.
4. Run `ai-workflow review audit <slug> --run-verify --reviewer auto`. When the project's commands cannot run in this checkout, pass their output from another run with `--evidence <file>`. The audit may start up to two specialists and one adjudication by itself. After `REVIEW_ADJUDICATION_FAILED`, check the doubtful findings yourself. Fix the findings and repeat until `PASS`, then run `ai-workflow spec phase <slug> Complete`.

## 4. Human Stop Gates

Stop and ask only for these:

1. Approval of the spec, after the Spec-Challenge returns `READY`.
2. Three failed review rounds in a row.
3. A real blocker or an open product question. Mark the task `blocked`.
4. Tasks with `Route: human-only`, including patches to protected files, and `ai-workflow review confirm` after a Tier 3 audit by the author's vendor.
5. `git push`, pull requests and destructive operations.

After approval, suggest a fresh session or `/compact` before the build starts.
