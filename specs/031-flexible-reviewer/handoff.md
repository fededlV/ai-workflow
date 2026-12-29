# Handoff Log: `031-flexible-reviewer`

- **Spec:** `specs/031-flexible-reviewer/spec.md`
- **Tasks:** `specs/031-flexible-reviewer/tasks.md`
- **Current Phase:** `Complete`
- **Author Agent:** `claude`
- **Created:** `2026-12-29`

---

## 1. Handoff Status

- **Spec Status:** `Approved`
- **Completed Tasks:** `T1`–`T8`
- **Pending Tasks:** none

---

## 2. Spec-Challenge & Review Notes

- **Decided by the human (`2026-12-29`):** a same-vendor Tier 3 audit needs human confirmation (`A8`).
- **Accepted by the human with the approval (`2026-12-29`):** same-vendor challenges and Tier 2 audits without confirmation (`A8`), and Tier 3 audits on the strongest models until Spec 032 (`A9`). `spec.md` still says "proposed", so that the challenge receipt stays current.
- **Build:** use Claude as the builder, because the Gemini quota is low (weekly 43 % until `2027-01-03`).
- **Challenge delay:** the 5-hour Gemini limit was used up when the draft was written (reset `2026-12-29T16:22:33Z`), so `challenge-r1` ran after the reset.

- **`challenge-r1` (`gemini`, `2026-12-29`): `NOT_READY`** (1 Blocking, 4 Important, 2 Minor). Each finding was checked against the code and accepted:
  1. (Blocking) `T8` could not pass its own verification command, because `verify_budgets.py` compares the edited rule block with the live `~/.claude/CLAUDE.md`: new command with throwaway `HOME`s, and the audit uses `--evidence`.
  2. Own-vendor receipts that did not pass, and unconfirmed audits in `Complete`: `S31.6b`, new `S31.6c`, `T5`.
  3. Confirmed Tier 3 transitions and the refusals of `review confirm`: `S31.5a`, `S31.5b`, `S31.5c`, `S31.5e`.
  4. `effort`, the token names of Claude, and the exact `usage` entries: `S31.7a`, `S31.7b`.
  5. Partial `prompt_routes`, prompt IDs checked on disk, and when the quota check runs: `S31.1b`, `S31.1c`, `S31.4b`, `S31.4c`.
  6. (Minor) `sdlc-tdd-builder`, the model table and vendor names in gate texts: `S31.6a`, `S31.8a`, `T5`, `T8`.
  7. (Minor) Unmeasured CLI facts: now measured, except the values of a real Claude limit error (`A1`, `A4`, `A5`).
- **Cost of `challenge-r1`:** the Gemini 5-hour quota went from 78 % to 41 % and the weekly one from 59 % to 51 % in 13 minutes. Other Gemini use in that time is not excluded.
- **`challenge-r2` (`gemini`, `2026-12-29`): `READY`** (0 findings). The Gemini 5-hour quota went from 41 % to 9 % and the weekly one from 50 % to 43 % in 11 minutes, with the same caveat.

- **`T6` script (from `T5`):** `/tmp/claude-1000/s/001295715847/scratchpad/apply_flexible_reviewer.py <checkout root>`, SHA-256 `7cdabf442638b079ee055ab1ccf6a8c1f20e909682d7f9f202ff79cc77070e14`. In a copy of this branch without `.git` it applied 15 edits to `review_runner.py` and 11 to `review_gate.py`, a second run refused, `py_compile` passed, and `test_review_runner.sh` gave `99 passed, 0 failed`, `test_review_gate.sh` `139 passed, 0 failed`. Before `T6` the same suites give 17 and 25 failures. `/tmp` is cleared on reboot.

- **`T8` regression:** the first run failed only in `test_devops_cloud_guardrails.sh`, whose `S15.2` check needs `GLOBAL_RULES.md` and `rules/` without uncommitted changes. After the commit, all 33 entries of the command passed.

- **`audit-r1` (`gemini`, `2026-12-29`): `PASS`** (25 of 25 criteria met, 0 blocking findings). Two suggestions are left for a follow-up, because a code change would make the audit stale:
  1. `bin/lib/quota.py`: suppress `ProcessLookupError` and `PermissionError` around `os.killpg` after a timeout. The runner already treats a failed quota check as unknown.
  2. `tests/validate_schemas.py`: `PROMPT_ID_PATTERN` rejects underscores, which `bin/ai-workflow` accepts. No current prompt has one.
- **Cost of `audit-r1`:** the weekly Gemini quota went from 42.6 % to 35.5 %. Other Gemini use in that time is not excluded.

### Parent Evidence (`2026-12-29`)

Reviewers must not call MCP tools or read `.git/`; use this evidence instead.

- **Baseline Commit:** `main` was at `2ab5d00c6789be8a7d92607f7f8cbd92f0eda9d2` with a clean tree before this draft. Only the three files of this spec are new.
- **Installed versions:** `agy` `1.6.5` (`tested` is `1.6.4`), Claude Code `2.1.358` (`tested` is `2.1.354`).
- **`A1`:** `agy usage --json` returned, shortened: `gemini-weekly` `remaining_fraction` `0.6525509357452393`, `reset_time` `2027-01-03T22:29:07Z`; `gemini-5h` `0`, `2026-12-29T16:22:33Z`; `3p-weekly` and `3p-5h` `1`, no `reset_time`. Token counts were `0`; it took 5.2 s.
- **`A2`:** `agy --output-format json --model gemini-4-neon-low --mode plan -p "Reply with OK"` exited `3`:

  ```text
  {"conversation_id":"<id>","status":"ERROR","response":"","error":"Individual quota reached. Please upgrade your subscription to increase your limits. Resets in 2h4m41s.","duration_seconds":1.759293276,"num_turns":1,"usage":{"input_tokens":0,"output_tokens":0,"thinking_tokens":0,"cache_read_tokens":0,"total_tokens":0},"finished_reason":"error"}
  ```

  Its stderr also has an `AGY_ERROR:` line with `"status":"RESOURCE_EXHAUSTED","error_code":429`.
- **`A1`, `agy usage --help`:** `Usage: agy usage [flags]`, `Show account quota usage`, flags `-h`, `--help`, `--json`, `--output-format`. `agy changelog`: `1.5.22`: `Added the agy usage subcommand to check account quota from the command line without starting a conversation`.
- **`A4`, `A5`:** a real `claude -p --output-format json --model haiku` run on `2.1.358` returned `is_error` `false`, `api_error_status` `null`, and `usage` with `input_tokens` `2`, `cache_creation_input_tokens` `9570`, `cache_read_input_tokens` `658`, `output_tokens` `209`, `output_tokens_details.thinking_tokens` `205`.
- **`T8`:** in a throwaway `HOME` after `sync-links`, `tests/verify_budgets.py` exits `0` and `tests/test_t4_skills.sh` gives `9 passed, 0 failed` on the baseline. The `T8` command was tried there with every suite in parallel: 30 of 32 passed in 4 min 21 s. `test_hooks.sh` (201 ms, limit 150 ms) and `test_devops_cloud_guardrails.sh` failed, and both passed alone, so the command now runs those two last, one at a time.
- **`A3`:** seven transcript records with error `rate_limit`, status `429`, for example `You've hit your 5-hour limit · resets 2:30am (<time zone>)`.
- **`A7`:** `pre-tool-guard.py --agent claude` answered `ask` for `ai-workflow review confirm demo --force-same-vendor`, and `allow` for the same command without the flag.
- **Usage since `2026-12-22`** (local telemetry, all projects): 33 runs on `gemini-4-carbon-high`, 23 successful: 14 of 19 challenges and 9 of 14 audits. The records do not say how many of the 10 failures were caused by quota.

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | gemini | gemini-4-carbon-high | 6c3e2bf6-e5cc-4559-83dc-017e10d7f78a | - | 2026-12-29 |
| challenge-r2 | gemini | gemini-4-carbon-high | d7af7fee-3052-4d25-b229-5bfb76ecd2f5 | - | 2026-12-29 |
| audit-r1 | gemini | gemini-4-carbon-high | 5cb59f92-7dca-45e8-9d60-9b34a3c80089 | - | 2026-12-29 |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | architect/spec-challenge@v4 | - | gemini-4-carbon-high | - | NOT_READY |
| challenge-r2 | architect/spec-challenge@v4 | - | gemini-4-carbon-high | - | READY |
| audit-r1 | reviewer/adversarial-diff-review@v6 | - | gemini-4-carbon-high | - | PASS |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-12-29` | `human` | A same-vendor Tier 3 audit closes only after human confirmation | Author and auditor of one vendor may share blind spots | `A8`, `S31.5b`, `S31.5c` |
| `2026-12-29` | `fede` | Approved Spec 031, `A8` and `A9` included; the build starts in a new session, in the sibling worktree `ai-workflow-worktrees/031-flexible-reviewer` | `~/.local/bin` links to the `main` checkout, so the live tools do not change during the build | `spec.md` |
| `2026-12-29` | `claude` | The quota check is a subprocess, not an import | Modules that the `Stop` gate imports are protected files; a new one would need a hook change | `A6` |
| `2026-12-29` | `claude` | An explicit reviewer is never replaced | The user's choice wins; only `auto` switches | `S31.4d` |
| `2026-12-29` | `claude` | Claude models through `agy` are left out | `ai-delegate` treats CLI and vendor as one; separating them touches receipts, routing and permissions | Section 6 |
