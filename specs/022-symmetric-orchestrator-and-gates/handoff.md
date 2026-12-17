# Handoff Log: `022-symmetric-orchestrator-and-gates`

- **Spec:** `specs/022-symmetric-orchestrator-and-gates/spec.md`
- **Tasks:** `specs/022-symmetric-orchestrator-and-gates/tasks.md`
- **Current Phase:** `Complete`
- **Author Agent:** `claude`
- **Created:** `2026-12-17`

---

## 1. Handoff Status

- **Spec Status:** `Approved`
- **Completed Tasks:** `T1`, `T2`, `T3a`, `T3b`, `T3c`, `T4`, `T5`, `T6`, `T7`, `T8`
- **Pending Tasks:** `None`

---

## 2. Spec-Challenge & Review Notes

### Parent Empirical Precondition Evidence (`2026-12-17`)
- `A1`: Read `/home/fede/.gemini/antigravity/builtin/skills/agy-customizations/docs/hooks.md` (lines 104-106, 424-471). Confirmed Antigravity `Stop` config is a flat array of handler objects, input payload uses camelCase (`continuationActive`, `terminationReason`, `fullyIdle`, `conversationId`, `cwd`, `workspacePaths`), and output is strict protojson `{"decision":"continue","reason":"..."}` vs `{"decision":""}`.
- `A2`: Verified live `claude -p --output-format json --model sonnet --effort low --permission-mode plan --tools "Read,Grep,Glob" --strict-mcp-config -- "<prompt>"` in both a throwaway main repo and a linked sibling worktree reading `<git-common-dir>/ai-workflow/reviews/demo/audit-r1.patch`. Returned `{"is_error":false,"result":"CANARY_WT_ALLOW_OK\nGlob, Grep, Read","permission_denials":[]}` — proving strict read-only tool allowlist and confirming `--` is required before the positional prompt.
- `A3`: Audited all 24 existing `specs/*/spec.md` in `~/.config/ai-workflow/`: 11 legacy specs (`004`, `005`, `006b`, `007`–`014`) still have `Current Phase: Build` and no `Review Gate:` header, confirming `Review Gate: auto` must stay opt-in.
- `A4`: Verified live `TMP_H="$(mktemp -d)" && HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null && HOME="$TMP_H" python3 -B tests/verify_budgets.py && HOME="$TMP_H" bash tests/test_t4_skills.sh && HOME="$TMP_H" bash tests/test_doctor.sh` all passed (`verify_budgets.py`: PASS; `test_t4_skills.sh`: 7/7 PASS; `test_doctor.sh`: 7/7 PASS).

### Round 1 Disposition (`challenge-r1`, `NOT_READY` — Claude Opus `high`)
Addressed all 15 findings (`B1`–`B3`, `I1`–`I7`, `M1`–`M5`).

### Round 2 Disposition (`challenge-r2`, `NOT_READY` — Claude Opus `high`)
All 13 findings addressed before Round 3:
- **B1 (Cross-vendor identity / `Complete` reopening across hosts):** Added `- **Author Agent:** \`claude | antigravity\`` in `handoff.md` (and template); `expected_reviewer` anchors on `Author Agent` first (falling back to opposite of host only when unset), and `Complete` accepts `PASS` from **either** valid reviewer on both hosts (`S22.1a`, `S22.2b`, `T3a` RED tests).
- **B2 (Masked loop failures, worktree `test_t0_rdd_env.sh` / `test_doctor.sh`, missing `run_all.sh` exports):** Wrapped `T7` verification in a `set -euo pipefail` subshell with `PYTHONDONTWRITEBYTECODE=1 AI_WORKFLOW_TELEMETRY=off AI_WORKFLOW_ENGRAM=off`; moved `tests/test_doctor.sh` into the throwaway-`HOME` synced block (empirically verified 7/7 PASS in `A4`); explicitly deferred `tests/test_t0_rdd_env.sh` to live `$HOME` `T8` (`S22.6a`, `S22.6c`, `T7`).
- **B3 (Unrelated / paused / cross-host sessions hijacked by `Build` gate):** Scoped `build` and `build-to-verify` strictly to the owning build session via `build-owner.json` (claimed atomically by `pre-tool-guard.py` on allowed edits to `specs/<slug>/{handoff,tasks}.md` with `session_id`/`conversationId`), preserved `last_build_fp` across user turns so pause turns stop immediately, added pause-friendly wording in block reasons, and added RED tests for unrelated session, pause turn, and second host (`S22.3b`, `T3b`, `T4`).
- **I1 (Stale `T9`/`T10` references):** Normalized all references across `spec.md` and `tasks.md` to `T1`–`T7` (Verify entry) and `T8` (human install).
- **I2 (Worktree runner binary):** Switched pre-merge commands in `S22.6a`/`S22.6b`/`T7`/`tasks.md` header to `./bin/ai-workflow`.
- **I3 (`--force` argparse abbreviation bypass):** Required `allow_abbrev=False` on `review_runner.py` parser and all subparsers + RED test (`S22.1a`, `T2`).
- **I4 (Additional hook-mutation / force-round routes):** Added `pre-tool-guard.py` `ask` guards for `install.sh --with-hooks`, direct `hooks/sync_hooks.py`, and direct `review_runner.py ... --force*` + tests (`S22.5a`, `T4`).
- **I5 (Unmatched task-like headings):** Expanded task heading separator regex (`:`, `.`, `-`, `–`, `—`) and required warning + suppressing `build-to-verify` when any task-like `### ` heading fails to parse or lacks `- **Status:**` (`S22.3a`, `T3b`).
- **M1–M5:** Fixed `S22.4b` budget numbers (`200` lines / `24,000` bytes per file, `10,000` bytes combined), documented committing approved spec/ADR before `git worktree add` (`Risk 4`), specified fail-open exit `0` on invalid `--agent` (`S22.2a`, `T3a`), clarified short-circuit reviewer precedence (`S22.1a`, `T2`), and added `AGENTS.md` to `Surfaces` and `T6` (`S22.5c`).

### Round 3 Disposition (`challenge-r3`, `READY` — Claude Opus `high`)
**Verdict: `READY FOR APPROVAL`** (0 Blocking, 5 Important, 7 Minor). All `I1`–`I5` and `M1`–`M7` polish items folded in cleanly before presenting for human approval:
- **I1:** Skip `session-owner.json` claim in `pre-tool-guard.py` when `AI_WORKFLOW_DELEGATED=1` (+ RED test in `T4`).
- **I2:** Every block (build and non-build) records full `(slug, gate_key, fp)` and `count = 1`; defined unwritable gate-state fallback on new turns (`S22.3b`, `T3c`).
- **I3:** Scoped `challenge-fix` and `audit-fix` to owning `session-owner.json` with pause-friendly wording (`S22.3`, `T3c`).
- **I4:** Defined `Author Agent` as author of content under review, added update step in `sdlc-tdd-builder`, and added `WARN` when `Author Agent` mismatches `session-owner.json` (`S22.2b`, `S22.4b`, `T3a`).
- **I5:** Always emit explicit `--reviewer <expected>` in gate reasons; warn & skip spec on invalid `Author Agent` (`S22.2b`, `T3a`).
- **M1–M7:** Moved basic `gate-state` persistence to `T3b`, clarified checkbox stripping in `S22.3a`, warned on `### Task <N>` headings, narrowed `S22.5a` wording + basename matching (`cd hooks && python3 sync_hooks.py`, `bash install.sh --with-hooks`), added `install.sh` help text update to `Surfaces`/`T6`, and split initial spec/ADR commit across two `<= 400`-line commits (`Risk 4`).

### Post-Approval Corrections (`2026-12-17`, approved by the human with the build plan)
- The `Verify` audit uses `--reviewer gemini`: Claude builds this change, so a Claude audit would be a same-vendor review. The `T7` live proof still uses Claude.
- The `T7` syntax check loops over the scripts, because `bash -n a b c` only checks `a`.
- The privacy row names `session-owner.json` instead of the earlier `build-owner.json`.

### Build Notes (`2026-12-17`)
- `T2`–`T4`: Claude prepared the protected files as patches and tested them in a throwaway clone. The human applied them with `git am` (commits `aafeec2`–`a3e7b1c`).
- The `T6` and `T7` verification commands now use a throwaway `HOME` for every suite. Five suites besides those named in `S22.6a` run `verify_budgets.py`, which compares the live `~/.claude/CLAUDE.md` with the new rule block and fails before installation.
- `T7` regression in the worktree at `781db20`: exit `0`, 385 checks passed, 0 failed. `tests/test_t0_rdd_env.sh` is left for `T8`.
- `T7` live proof in a throwaway repository, `ai-workflow review challenge split-cents --reviewer claude`, run from the throwaway clone with the same file tree as `781db20`: Claude session `f4619bba-c5cf-4772-ac4d-5b887eac6081`, `REVIEW_VERDICT: NOT_READY` for a deliberately incomplete spec, exit `1`, receipt with `"reviewer": "claude"`.

- `T8`: PR #2 was merged as `19bd3eb` and the human ran `ai-workflow sync-links --with-hooks`. A second dry run reported 0 changes, and `bash tests/run_all.sh` on the live `$HOME` exited `0` (396 checks passed, `S13.4` included).

### Audit Disposition
- **audit-r1 (Gemini): FAIL, 3 blocking, 2 non-blocking. All accepted.**
  - `B1`, fixed in `49dea3e`: the human gate in `pre-tool-guard.py` parses interpreter options per family, so `python3 -O`, `-X -n`, `bash -eo pipefail` and similar forms no longer hide the script.
  - `B2`, fixed in `49dea3e`: `review_gate.py` accepts only no arguments, `--agent <name>` or `--agent=<name>`.
  - `B3`, fixed in the evidence: the live proof was repeated from this worktree at `49dea3e` (Claude session `af53affd-7abf-48f7-9194-6a25c648b88d`, `NOT_READY`, exit `1`, `"reviewer": "claude"`), and its raw output is part of the audit evidence. Regression: exit `0`, 387 checks passed.
  - Both non-blocking notes are fixed: the approval reminder is only in `challenge-fix`, and the mislabeled runner test was renamed.

- **audit-r2 (Gemini): PASS, 0 blocking, 1 non-blocking.** Accepted without changes: a comment in `pre-tool-guard.py` still says "Claude Stop gate". Editing it would make the audit stale.

### Challenge Rounds
- `challenge-r1`: `NOT_READY` (3 Blocking, 7 Important, 5 Minor — addressed).
- `challenge-r2`: `NOT_READY` (3 Blocking, 5 Important, 5 Minor — addressed).
- `challenge-r3`: `READY` (0 Blocking, 5 Important, 7 Minor — all polish items folded in; ready for human `Status: Approved`).

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | claude | opus | 5c9d257c-93a3-48f0-9067-9a4a9d7f9c15 | - | 2026-12-17 |
| challenge-r2 | claude | opus | d4316a84-6a21-445e-9bf8-922d99d31510 | - | 2026-12-17 |
| challenge-r3 | claude | opus | 9295fbcf-d47f-414e-8e1f-70fa371dec0c | - | 2026-12-17 |
| audit-r1 | gemini | - | 3c5159e9-d73b-4271-a33a-ea6c65a4b3ee | - | 2026-12-17 |
| audit-r2 | gemini | - | 9c8ca1d9-a441-4d49-87a7-5790476dbb60 | - | 2026-12-17 |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | architect/spec-challenge@v3 | - | opus | - | NOT_READY |
| challenge-r2 | architect/spec-challenge@v3 | - | opus | - | NOT_READY |
| challenge-r3 | architect/spec-challenge@v3 | - | opus | - | READY |
| audit-r1 | reviewer/adversarial-diff-review@v3 | - | - | - | FAIL |
| audit-r2 | reviewer/adversarial-diff-review@v3 | - | - | - | PASS |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-12-17` | Antigravity | Anchor cross-vendor expected reviewer on `Author Agent` in `handoff.md` and let `Complete` accept `PASS` from either reviewer | Prevents host ping-pong in `Challenge`/`Verify` and prevents reopening finished Claude-audited or Gemini-audited specs when switching hosts | `S22.1a`, `S22.2b`, `ADR 0008` |
| `2026-12-17` | Antigravity | Scope `build`, `build-to-verify`, `challenge-fix`, and `audit-fix` via orchestrator-only `session-owner.json` + cross-turn `last_build_fp` | Prevents unrelated Q&A sessions, secondary hosts, delegated workers (`AI_WORKFLOW_DELEGATED=1`), or human pause turns from being hijacked while keeping active loops autonomous | `S22.3b`, `ADR 0008` |
| `2026-12-17` | Antigravity | Keep `Review Gate: auto` as opt-in marker (`manual` as opt-out) | 11 legacy finished specs (`004`–`014`, incl. `006b`) still show `Current Phase: Build` without `Review Gate:`; gating missing headers would reopen them | `A3`, `S22.3` |
| `2026-12-17` | Antigravity | Enforce `--tools Read,Grep,Glob --strict-mcp-config --` for Claude `plan` mode | Strict allowlist eliminates `Bash`, `Edit`, `Write`, `Monitor`, `Agent`, and MCP write tools while still reading `<git-common-dir>/ai-workflow/` from main repo and linked worktrees | `A2`, `S22.1b` |
| `2026-12-17` | Antigravity | Restrict `Inline Default` to Tier 1 and introduce `sdlc-orchestrator` for Tier 2/3 | Keeps main Orchestrator context lean for long sessions while workers run in disposable isolated contexts returning `<= 15`-line reports | `S22.4`, `ADR 0008` |
| `2026-12-17` | Antigravity | Disable argparse abbreviation (`allow_abbrev=False`) and guard all 4 hook-mutation/`--force*` routes in `pre-tool-guard.py` | Closes abbreviation and alternate-entrypoint bypasses of human gates while keeping safe local commits/reviews frictionless | `S22.1a`, `S22.5a`, `ADR 0008` |
