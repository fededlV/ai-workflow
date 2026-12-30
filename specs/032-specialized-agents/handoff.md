# Handoff Log: `032-specialized-agents`

- **Spec:** `specs/032-specialized-agents/spec.md`
- **Tasks:** `specs/032-specialized-agents/tasks.md`
- **Current Phase:** `Complete`
- **Author Agent:** `claude`
- **Created:** `2026-12-29`

---

## 1. Handoff Status

- **Spec Status:** `Approved`
- **Completed Tasks:** `T1`–`T7`
- **Pending Tasks:** none. After the merge, the human runs `sync-links` and `bash tests/run_all.sh` on `main`.

---

## 2. Spec-Challenge & Review Notes

- **Accepted by the human with the approval (`2026-12-30`):** the quota for the replay, with Claude first (`A7`), and specialists in Tier 2 (`A8`). `spec.md` still says "proposed", so that the challenge receipt stays current.

- **`challenge-r1` (`gemini`, `2026-12-29`): `NOT_READY`** (3 Blocking, 3 Important, 2 Minor). All accepted:
  1. (Blocking) The replay demanded both vendors but allowed skipping one, and did not say how doubtful findings count: `S32.6b`, `T6`.
  2. (Blocking) ID syntax, reserved names and allowed keys of the policy: `S32.1a`, `S32.1d`.
  3. (Blocking) Suites that `T2` and `T6` would break, and which key sets the Tier 3 route: `S32.6c`, `T2`, `T6`.
  4. `parts` in receipts, and audits without an `Author Agent`: `S32.2g`.
  5. `spec lint` with an invalid policy or an empty value: `S32.4b`.
  6. `AGENTS.md` and `plugin.json` also count nine skills: `S32.7a`, `T5`, `T7`.
  7. (Minor) IDs both named and matched, and the end state of a failed adjudication: `S32.1a`, `S32.3d`.
  8. (Minor) Line limits of two skills: `A6`, `T5`, `T7`.
- **Cost of `challenge-r1`:** 2,678,719 cache-read, 291,720 input and 47,383 output tokens; the weekly Gemini quota went from 34.6 % to 32.9 %.

- **`challenge-r2` (`gemini`, `2026-12-29`): `NOT_READY`** (1 Blocking, 1 Important, 1 Minor; all 8 findings of round 1 resolved). All accepted:
  1. (Blocking) Four more suites hardcode prompt versions, the skill count or Tier 3 routes: `T2`, `T5`, `T6`. A search of `tests/` found further suites that use the changed prompts; `T2` now runs them too. The skill count in `AGENTS.md` moved from `T7` to `T5`, so that one task changes it and its test.
  2. `prompt` allowed `reviewer/../`: `S32.1d`.
  3. (Minor) Where the replay files go for Gemini: `T6`.

- **`challenge-r3` (`gemini`, `2026-12-29`): `READY`** (0 Blocking, 0 Important, 2 Minor). The spec and tasks stay unchanged so that the receipt stays current. Notes for the build:
  1. `T2`: `VERDICT_SCHEMAS` ends with four schemas; `challenge` stays in it.
  2. `T3`: `read_receipt` checks the `name` in `parts` only against `[a-z][a-z0-9-]*`, not against the policy, so that removing a specialist does not corrupt old receipts.
- **Cost of the three rounds:** the weekly Gemini quota went from 34.6 % to 30.3 %.

- **`T4` script (from `T3`):** `/tmp/claude-1000/s/179413413374/scratchpad/apply_specialists.py <checkout root>`, SHA-256 `90a48a374a4cb270439516feb900b154b12642b6835d47999e5703a269339deb`. In a copy of this branch without `.git` it applied 21 edits, a second run refused, and `py_compile` passed. In that copy: `test_review_runner.sh` `99 passed, 0 failed`, `test_review_specialists.sh` `43 passed, 0 failed`, `test_review_gate.sh` `140 passed, 0 failed`. Before `T4`, `test_review_specialists.sh` gives `2 passed, 41 failed`. `/tmp` is cleared on reboot.

- **`T4` (`2026-12-30`):** applied and committed by the human in `2efd6eb`. The file is identical to the tested copy.
- **`T6` replay (`2026-12-30`):** results in `docs/adr/0014-specialized-reviewers.md`. Neither vendor found `D1`-`D4` at `medium`, so `policies/model-routing.json` does not change. Gemini stopped after case 021, at 20.8 % of its weekly quota (reset `2027-01-03`), and the human decided on `2026-12-30` not to run the other two cases.
- **`T7` regression (`2026-12-30`):** exit `0` at `c854edf`, 34 suites and `verify_budgets.py`, each in a throwaway `HOME`. `test_t0_rdd_env.sh` is left for the human after the merge.
- **`audit-r1` (`gemini`, `2026-12-30`): `PASS`**, all 27 criteria met, 0 blocking, 1 non-blocking, with the `security` specialist and the general auditor. Accepted without a change: `render_report` in `bin/lib/review_runner.py` replaces the verdict marker in one pass, so repeated colons can leave a second marker in the printed text. The exit code and the receipt are not affected, and the file is protected. The weekly Gemini quota went from 21.3 % to 13.7 %.
- **Finding outside this spec:** in `hooks/pre-tool-guard.py`, `split_shell_segments_checked` keeps line breaks as tokens. A backslash before a line break, `&&` before a line break, or a blank line therefore separates a command from its options or joins two commands, and `check_human_gate_segment` does not see the gated command. Found by the Claude replay of 022; the code of that function is unchanged today. The file is protected, so it needs its own spec and a human.

### Parent Evidence (`2026-12-29`)

Reviewers must not call MCP tools or read `.git/`; use this evidence instead.

- **Baseline Commit:** `main` was at `da047efcc4757627557325a1145bf610f91d7ad9` with a clean tree. Only the three files of this spec are new.
- **`A1`:** the rules of `S32.1a` were applied with Python `fnmatch.fnmatchcase` to the lowercase paths of each spec's commits, without `specs/`. Size of the matching files' diff against the whole diff, in bytes: 022 `7384` of `186295`; 026 `2313` of `214960`; 027 `8147` of `167636`; 029 `3201` of `46533`; 030 `357` of `72603`; 031 `1734` of `193189`, all `security`. No match in 021, 025 and 028.
- **`A2`:** `ai-workflow metrics --json`, entry `gemini-4-carbon-high` with `reviewer/adversarial-diff-review`: `runs_with_usage` `1`, `input_tokens` `273410`, `output_tokens` `47137`, `cache_read_tokens` `4058550`, `thinking_tokens` `38559`.
- **`A3`:** in an empty Git repository, `claude -p --model haiku --permission-mode acceptEdits` and `agy --model gemini-helium-low --mode accept-edits` were told to load `sdlc-testing-strategy` and to answer with its quarantine limit. Both answered `14`, which is correct, with no denied action.
- **`A6`:** `verify_budgets.py` in a throwaway `HOME` after `sync-links`: `sdlc_skills=9/19535 B`.
- **`A7`:** `agy usage --json` at about `2026-12-29T22:54Z`: `gemini-weekly` `0.346`, reset `2027-01-03T22:29:07Z`; `gemini-5h` `0.715`.
- **`S32.6b`:** the defects come from the `audit-r1` notes in the handoffs of Specs 021, 022 and 025. Each commit is the last one before the audit result was recorded or fixed. The third blocking finding of 022 was about missing evidence of a live run and cannot be replayed. Diff sizes: `134598`, `186295` and `66126` bytes.

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | gemini | gemini-4-neon-high | 7a92dfb4-b1f0-4391-9600-855480be69e6 | - | 2026-12-29 |
| challenge-r2 | gemini | gemini-4-neon-high | 55e1fa54-9c87-499e-8850-19452479efcd | - | 2026-12-29 |
| challenge-r3 | gemini | gemini-4-neon-high | f5e24466-5585-4c1c-a496-60b66ea4cd41 | - | 2026-12-29 |
| audit-r1-security | gemini | gemini-4-carbon-medium | 613d4621-5573-45bd-8fda-c5cb0bdfe502 | - | 2026-12-30 |
| audit-r1 | gemini | gemini-4-carbon-high | 9158455b-72e3-4228-a943-5b548ebab860 | - | 2026-12-30 |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | architect/spec-challenge@v4 | - | gemini-4-neon-high | - | NOT_READY |
| challenge-r2 | architect/spec-challenge@v4 | - | gemini-4-neon-high | - | NOT_READY |
| challenge-r3 | architect/spec-challenge@v4 | - | gemini-4-neon-high | - | READY |
| audit-r1-security | reviewer/security-audit@v2 | - | gemini-4-carbon-medium | - | PASS |
| audit-r1 | reviewer/adversarial-diff-review@v7 | - | gemini-4-carbon-high | - | PASS |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-12-29` | `claude` | Only doubtful `Blocking` findings go to `high` effort, not the whole audit | A second full audit reads all the context again | `S32.3b` |
| `2026-12-29` | `claude` | Specialists run before the general auditor | A failed specialist then wastes a small run, not the large one | `S32.2a` |
| `2026-12-29` | `claude` | When auditors disagree, the more severe finding wins | They review different things, so a general `PASS` does not refute a specialist | `S32.2d` |
| `2026-12-29` | `claude` | The general Tier 3 audit moves to `medium` only per vendor and after a replay | `medium` is a hypothesis; without proof the present route stays | `S32.6c` |
| `2026-12-30` | `claude` | The adjudicator confirms a finding that the files neither prove nor refute | A rejected real defect would pass the audit, and a false one costs only a correction round (`R4`) | `S32.3b` |
| `2026-12-30` | `claude` | `specialists.py extract` cuts the diff for a specialist | The runner may not import that file (`A5`), and a second parser of Git headers in it could disagree with the first | `S32.2a` |
| `2026-12-30` | `claude` | The runner tests of this spec are a separate suite with three parallel groups | Inside `test_review_runner.sh` they made it take more than four minutes | `T3` |
