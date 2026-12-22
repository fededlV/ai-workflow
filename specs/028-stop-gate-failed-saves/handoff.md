# Handoff Log: `028-stop-gate-failed-saves`

- **Spec:** `specs/028-stop-gate-failed-saves/spec.md`
- **Tasks:** `specs/028-stop-gate-failed-saves/tasks.md`
- **Current Phase:** `Complete`
- **Author Agent:** `claude`
- **Created:** `2026-12-20`

---

## 1. Handoff Status

- **Spec Status:** `Approved`
- **Completed Tasks:** `T1`–`T3`
- **Pending Tasks:** `None`

---

## 2. Spec-Challenge & Review Notes

- **Refresh (`2026-12-22`, after Specs 026 and 027):** Baseline Commit moved to `d49498d`. The `challenge-r5` receipt no longer matches, so the challenge runs again. Changes:
  - The binding notes of `challenge-r5` are now part of the spec and tasks (`S28.1e`, `S28.1f`, `S28.1h`, `T1`, rollback).
  - New: replayed `api-request-blob` records (`A4`, `S28.1g`) and background commands as a known limit (`A3`).
  - The audit uses `--run-verify` and `ai-workflow spec phase` (Spec 026).
  - Branch `feat/028-stop-gate-failed-saves` still points at `8d1ef7a` and has no commits of its own; fast-forward it to `main` before `T1`.

- **Attempts `challenge-r1`–`r4` (`gemini`, `2026-12-20`): no verdict** (`REVIEW_DELEGATE_FAILED`, exit `7`, not counted as rounds). The reviewer's headless plan mode denied `read_file(/home/fede/.config/ai-workflow/.git/HEAD)` while it tried to verify the Baseline Commit itself (agy transcript, step 29). The Parent Evidence below now supplies it; reviewers must not read `.git/` and should use this evidence instead.

- **`challenge-r5` (`gemini`, `2026-12-20`): `READY`** (0 Blocking, 3 Important, 4 Minor). Carried as binding implementation notes; spec/tasks left unchanged so the READY receipt stays current:
  1. **`T1`:** success is `not block.get("is_error")` (same as `git commit`), so an omitted `is_error` counts as success; add a test for a successful save `tool_result` without the `is_error` key.
  2. **`T1`:** track a save only when `block.get("id")` is a non-empty `str`, and match only a non-empty `str` `tool_use_id` (no `str(None)` collisions).
  3. **`T1`:** before handing off to `T2`, `py_compile` the scratch script and run it in a disposable `mktemp -d` copy of the repo (detached from git), with `tests/test_review_gate.sh` GREEN there.
  4. **`T1` (Minor):** clear only commits whose `tool_use` came before the successful save (sequence number), not `pending.clear()`; update the `unsaved_commit()` docstring.
  5. **Minors:** rollback is reverting the merge commit (or `T1`–`T3`), not `T2` alone; while waiting on `T2`, mark `T3` `[!] blocked (waiting on T2)` so the build gate does not loop; Verify `--evidence` is a `mktemp` file outside the repository.

- **`challenge-r6` (`gemini`, `2026-12-22`): `READY`** (0 Blocking, 0 Important, 2 Minor). Carried as binding notes for `T1`; spec/tasks left unchanged so the READY receipt stays current:
  1. Record positions with `max()`, so results that arrive out of order cannot lower the last commit or save number.
  2. Add tests for a failed save whose `tool_result` is repeated without an error (still reminds) and for an unhashable id such as `[]` or `{}` (no exception).

- **`T1` (`2026-12-22`, commit `a97be6f`):**
  - Worktree: `/home/fede/.config/ai-workflow-worktrees/spec-028`.
  - Scratch script for `T2`: `/tmp/claude-1000/s/504312043254/scratchpad/apply_gate_failed_saves.py <repository root>`.
  - `bash tests/test_review_gate.sh` before `T2`: `115 passed, 13 failed` (only `S28.1a`, `c`, `g`, `h` cases). In a disposable copy without `.git` with the script applied: `py_compile` passes, `128 passed, 0 failed`, and a second run of the script is refused.

- **`T2` (`2026-12-22`, commit `70b483e`, applied by the human):** the diff is the edit of the scratch script. `tests/test_review_gate.sh`: `128 passed, 0 failed`.
- **`T3` (`2026-12-22`):** offline regression passes: schemas, budgets, and all 31 `tests/test_*.sh` files except `test_t0_rdd_env.sh`. The files ran three at a time, each in its own throwaway `HOME`, instead of one after another in a shared one.

- **Verify deviation (`2026-12-22`):** `tasks.md` asks for `--run-verify`, which exits `8` here before any reviewer runs. `tests/run_all.sh` stops at `test_t0_rdd_env.sh` `S0.2.1a`/`S0.2.1b`, because the live `~/.local/bin` links point at the `main` checkout and not at this worktree (known limit, Spec 026 `B5`). The audit uses `--evidence` with the output of the `T3` regression. After the merge, run `bash tests/run_all.sh` in the `main` checkout.

- **Attempt `audit-r1` (`gemini`, `2026-12-22`): no verdict** (`REVIEW_DELEGATE_FAILED`, exit `7`, not counted as a round). The reviewer called an MCP tool, which headless plan mode denies. Reviewers must not call MCP tools (including `codebase-memory`) or read `.git/`; the diff, the repository files and the supplied evidence are enough.

- **Audit `audit-r2` (`gemini`, `2026-12-22`): `PASS`** (9 of 9 criteria met, 0 Blocking, 1 NonBlocking). Follow-up, left out so that the audited content does not change: in `tests/test_review_gate.sh`, the older `S21.9` case `q1` adds `mem_save` to a transcript that already has a successful save, so it proves nothing. It should start from a new transcript with one commit. The `S28.1` cases cover that behavior.

### Parent Evidence (`2026-12-22`, current)

Reviewers must not read `.git/`; use this evidence instead.

- **Baseline Commit:** `git rev-parse HEAD` on `main` → `d49498d5142a0f29979fbde3acf4406fc6aeb084`. The spec files are untracked drafts; no code has changed since.
- **Drift since `8d1ef7a`:** `bin/lib/review_gate.py` changed only in the `build-to-verify` and `audit-run` reason texts (`050aac2`); `unsaved_commit()` is identical. `hooks/pre-tool-guard.py` is unchanged and still protects `bin/lib/review_gate.py` (line 32).
- **Baseline tests:** `bash tests/test_review_gate.sh` → `Summary: 105 passed, 0 failed`.
- **Transcripts of this repository** (Claude Code `2.1.317`–`2.1.354`, `~/.claude/projects/-home-fede--config-ai-workflow/*.jsonl`):
  - Every recorded `mem_save` and `mem_session_summary` result has `is_error: true`. Successful saves through the CLI have `is_error: false`.
  - A command moved to the background gets `{"resultType":"task",...,"status":"working",...}` without `is_error`.
  - No commit or save call lacks a result. Order of records per tool id, all tools (`U` = `tool_use`, `R` = `tool_result`): `URUR` 1038, `UR` 462, `URU` 374, `URR` 8, `U` 1. The later `U`/`R` come mostly from lines with `type: "api-request-blob"` (keys `hash`, `message`, `sessionId`, `type`).
  - Three rules compared at 251 turn ends (`stop_reason: end_turn`): the current code is silent at 20 where the order-based rule of `T1` reminds; clearing on a successful result without ignoring replays never differed from the order-based rule.

### Parent Evidence (`2026-12-20`, superseded)

- **Baseline Commit:** `git rev-parse --verify '8d1ef7af3dd2000694bdc02956339f2d0aa8d13a^{commit}'` → `8d1ef7af3dd2000694bdc02956339f2d0aa8d13a`; `git log -1 --format='%h %s' 8d1ef7a` → `8d1ef7a Merge branch 'feat/025-engram-auto-mode-memory-adapter'`; `git rev-parse main` → the same SHA (baseline is `main` after the Spec 025 merge). The spec files are untracked drafts; no code has changed since the baseline.
- **`A1` transcript shape (real Claude Code `2.1.353` transcripts, `~/.claude/projects/-home-fede--config-ai-workflow/*.jsonl`):** each `tool_use` block (`id`, `name`, `input`) sits in an assistant message's `content`, and its `tool_result` (`tool_use_id`, `is_error`, `content`) in a later message of type `user`.
  - Auto-mode-refused `mcp__engram__mem_save` → `{"tool_use": "mcp__engram__mem_save", "tool_result.is_error": true, "msg": "user"}`.
  - Bash command exiting non-zero → `{"is_error": true, "content": "Exit code 2\n…"}`; the result text starts with `Exit code <N>`.

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | gemini | gemini-4-neon-high | ac6ff2c1-e6d9-40b8-a9b3-aee51f8a81dd | - | 2026-12-20 |
| challenge-r2 | gemini | gemini-4-neon-high | 637b69b4-b217-4be4-b04a-b3706186965e | - | 2026-12-20 |
| challenge-r3 | gemini | gemini-4-neon-high | 974b0f49-5fd6-41c2-966c-cc66ba89e372 | - | 2026-12-20 |
| challenge-r4 | gemini | gemini-4-neon-high | 5b205be3-4041-4608-b021-0c70278dc363 | - | 2026-12-20 |
| challenge-r5 | gemini | gemini-4-neon-high | ea56cc64-fc0b-4b5a-9790-303e6a13a1e7 | - | 2026-12-20 |
| challenge-r6 | gemini | gemini-4-neon-high | bf469958-40f0-4327-beb8-e196672fae28 | - | 2026-12-22 |
| audit-r1 | gemini | gemini-4-neon-high | c40eab3f-95ff-409a-a389-af87a5c09c41 | - | 2026-12-22 |
| audit-r2 | gemini | gemini-4-neon-high | 5d2e6e53-2dd7-4f71-aeaf-ae42bc5d3275 | - | 2026-12-22 |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | architect/spec-challenge@v3 | - | gemini-4-neon-high | - | - |
| challenge-r2 | architect/spec-challenge@v3 | - | gemini-4-neon-high | - | - |
| challenge-r3 | architect/spec-challenge@v3 | - | gemini-4-neon-high | - | - |
| challenge-r4 | architect/spec-challenge@v3 | - | gemini-4-neon-high | - | - |
| challenge-r5 | architect/spec-challenge@v3 | - | gemini-4-neon-high | - | READY |
| challenge-r6 | architect/spec-challenge@v4 | - | gemini-4-neon-high | - | READY |
| audit-r1 | reviewer/adversarial-diff-review@v5 | - | gemini-4-neon-high | - | - |
| audit-r2 | reviewer/adversarial-diff-review@v5 | - | gemini-4-neon-high | - | PASS |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-12-20` | `-` | `-` | `-` | `-` |
