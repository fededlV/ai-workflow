# Handoff Log: `025-engram-auto-mode-memory-adapter`

- **Spec:** `specs/025-engram-auto-mode-memory-adapter/spec.md`
- **Tasks:** `specs/025-engram-auto-mode-memory-adapter/tasks.md`
- **Current Phase:** `Verify`
- **Author Agent:** `claude`
- **Created:** `2026-12-20`

---

## 1. Handoff Status

- **Spec Status:** `Approved`
- **Completed Tasks:** `T1` (`481fffb`), `T2` (`ae3bb97`, human-applied), `T3` (`a6c37c1`), `T4`
- **Pending Tasks:** `T5` (`Route: human-only`, post-merge)
- **`T4` Regression Evidence (`2026-12-20`):** exit `0`, 27 suites (all 28 `tests/test_*.sh` except `test_t0_rdd_env.sh`) in a throwaway `HOME` after `sync-links`, plus `bash -n`, `validate_schemas.py`, `verify_budgets.py`. Log: `/tmp/claude-1000/s/832061308249/scratchpad/spec-025-t4.Kro8.log`.

---

## 2. Spec-Challenge & Review Notes

- **Round 1 (`gemini`, `2026-12-20`): `NOT_READY`.** Addressed: live `sync-links` post-merge (`S25.4b`, `T5`); protected-path patch flow (`A6`, `T1`/`T2`); evaluation order, input validation, one-line argparse errors, `OSError` → exit `4` (`S25.1`); `unset AI_WORKFLOW_ENGRAM ENGRAM_PROJECT` (`A7`); leading-dash probe and fix (`A2`, `S25.1h`); `resolve_script_dir` dispatch; reminder keeps `mem_save`/`do not retry`; secret scan over topic/project; ROADMAP §2/§9 refs; `jq` null guard and rollback (spec §5).
- **Round 2 (`gemini`, `2026-12-20`): `NOT_READY`** (first attempt was a delegate read-permission failure, not counted). Addressed: `T4` runs in a throwaway `HOME` excluding `test_t0_rdd_env.sh`, live `run_all.sh` moved to `T5`; explicit argv parser so `--title -T` works (`S25.1`, `S25.1h`); reachable `OSError` (missing-interpreter shebang) and not-found cases (`S25.1f`); disposable copy detached from worktree git; `T5` verification runs `run_all.sh`; `-h`/`--help`; subshell for `trap`.
- **Round 3 (`gemini`, `2026-12-20`): `READY`.** Minor findings carried as `T1` implementation notes (spec/tasks left unchanged so the READY receipt stays current):
  1. Reject empty `--cwd` before `Path(cwd).is_dir()` (`Path("")` resolves to `.`); validate topic with `re.fullmatch` (a `$` anchor accepts a trailing `\n`); reject `\x00` in title/project/content with exit `2` (`subprocess.run` raises `ValueError`, not `OSError`).
  2. Treat `-h`/`--help` as help only in option position during the argv scan (`--title -h` is a title).
  3. Use `rm -rf "$COPY/.git"` in the `T1` detach step; add `PYTHONDONTWRITEBYTECODE=1 AI_WORKFLOW_TELEMETRY=off` to the `T4` loop.

### Parent Evidence (`2026-12-20`)

- **Baseline Commit:** `fb4bff7498ada603fda5c95801fbf5ba477d7344` (`main`).
- **Versions:** `engram 3.7.2` (plugin `engram@engram 0.1.16`), `gentle-ai 4.5.0`, Claude Code `2.1.353`, `codebase-memory-mcp 0.13.0`.
- **Hook output** (`engram hook claude-pre-tool-use`, sample `mem_save` payload): `{"hookSpecificOutput":{"hookEventName":"PreToolUse","updatedInput":{"content":"c","session_id":"x","title":"t"}}}`.
- **Live refusal:** `mcp__engram__mem_save` in auto mode → "a hook changed this call's input after auto mode reviewed it, so the review does not cover what would run."
- **Engram CLI probe** (throwaway `ENGRAM_DATA_DIR`): all 7 allowlisted types and `bogus` exit `0`; same-topic resave → `Memory saved: #1 "t-up" (decision)` (upsert).
- **Leading-dash probe:** `engram save t "- What: x"` → exit `1` `unknown save flag`; `--` unsupported; `" - What: x"` → exit `0`, stored as `- What: x`; omitted `--type` stores `manual`.
- **Bash route:** `hooks/pre-tool-guard.py --agent claude` → `permissionDecision: allow`, no `updatedInput`.
- **Registrations:** `~/.claude.json` `mcpServers.engram` only; plugin `0.1.16` has no `.mcp.json`; `permissions.allow` has no `mcp__engram__*` entries.

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | gemini | gemini-4-neon-high | aed892c3-0dd3-4629-943e-cfc9aa73e58a | - | 2026-12-20 |
| challenge-r2 | gemini | gemini-4-neon-high | ca6a4701-f3ce-4dda-9653-b8a17bd809d7 | - | 2026-12-20 |
| challenge-r3 | gemini | gemini-4-neon-high | ae67d5fd-3cbe-4b9f-a95c-6cff41e173dc | - | 2026-12-20 |
| challenge-r4 | gemini | gemini-4-neon-high | 9254c1ed-e202-4da1-a024-09f32ad898ac | - | 2026-12-20 |
| audit-r1 | gemini | gemini-4-neon-high | abf3cf56-cbc7-4632-b560-af5f415485c4 | - | 2026-12-20 |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | architect/spec-challenge@v3 | - | gemini-4-neon-high | - | NOT_READY |
| challenge-r2 | architect/spec-challenge@v3 | - | gemini-4-neon-high | - | - |
| challenge-r3 | architect/spec-challenge@v3 | - | gemini-4-neon-high | - | NOT_READY |
| challenge-r4 | architect/spec-challenge@v3 | - | gemini-4-neon-high | - | READY |
| audit-r1 | reviewer/adversarial-diff-review@v4 | - | gemini-4-neon-high | - | FAIL |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-12-20` | `human` | Split roadmap Spec 025: Engram auto-mode adapter first; third-party resilience becomes Spec 027 | Adapter is small and blocking today; resilience needs separate per-tool contract research | `ROADMAP §9` |
