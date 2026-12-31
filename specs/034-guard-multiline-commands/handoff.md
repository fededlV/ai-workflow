# Handoff Log: `034-guard-multiline-commands`

- **Spec:** `specs/034-guard-multiline-commands/spec.md`
- **Tasks:** `specs/034-guard-multiline-commands/tasks.md`
- **Current Phase:** `Complete`
- **Author Agent:** `claude`
- **Created:** `2026-12-30`

---

## 1. Handoff Status

- **Spec Status:** `Approved` (second design, `2026-12-31`)
- **Completed Tasks:** `T1`–`T16`
- **Pending Tasks:** none. The human confirmed the same-vendor audit (`2026-12-31`). After the merge the human ran `bash tests/run_all.sh` on `main`: exit `0` (`2026-12-31`).

---

## 2. Spec-Challenge & Review Notes

- **Number:** 034, because Spec 032 and the roadmap already use 033 for the incremental review rounds. This spec is built first.
- **Reviewer:** `--reviewer claude` for the challenge and the audit, by decision of the human (`2026-12-30`).

- **`challenge-r1` (`claude`, `2026-12-30`): `READY`** (0 Blocking, 4 Important, 4 Minor). All were accepted and checked against the code, so the spec changed and the challenge runs again:
  1. Errors and slow input: `S34.4c`, `S34.4e`.
  2. Weaker decisions after a keyword is skipped: `S34.4d`, `T2`.
  3. Heredocs inside `"$(...)"`: `S34.2c`, section 6.
  4. All suites that run the guard, before the human applies the script, in a clone with `.git`: `T2`, `T3`.
  5. (Minor) Hash, diff review and failure path in `T3`.
  6. (Minor) Wrappers: `/usr/bin/env`, `-c --` and `-eo pipefail -c` in `S34.3`; the others in section 6.
  7. (Minor) Heredoc and quote boundaries: `S34.2b`–`S34.2d`, `S34.4b`.
  8. (Minor) The case of `R2` in section 6.

- **`challenge-r2` (`claude`, `2026-12-30`): `NOT_READY`** (1 Blocking, 3 Important, 4 Minor). The last Minor asks for no change; the others were accepted and measured:
  1. (Blocking) `(` before a line break: `S34.1b`.
  2. The `if grep` case is denied on the baseline: `T1`, `S34.4d`.
  3. A fallback could hide a broken reader: `S34.4c`, `S34.4e`.
  4. Multi-line forms inside a heredoc body: `S34.2c`.
  5. (Minor) Wrappers with a path and `$'...'`: `S34.3b`, `S34.2b`.
  6. (Minor) The comparison can be repeated: `S34.4d`, `T2`, `T4`.
  7. (Minor) Input above the tested size: `S34.4e`, `R4`.

- **`challenge-r3` (`claude`, `2026-12-30`): `READY`** (0 Blocking, 2 Important, 4 Minor). All were accepted and measured. The two Important ones change criteria, so the challenge runs once more:
  1. Places of the backslash that fail today, and `true && \`: `S34.1a`.
  2. Weaker decisions that match the one-line form, and the fallback: `S34.4d`, `R4`.
  3. (Minor) `>|` and `>&`: section 6.
  4. (Minor) Wording of the fallbacks: `S34.2d`, `S34.4c`.
  5. (Minor) Quadratic patterns: a time limit inside the guard replaces the limit of 200,000 characters: `S34.4e`, `R4`, `R5`.
  6. (Minor) Size of the evidence commit: `T2`.

- **`challenge-r4` (`claude`, `2026-12-30`): `NOT_READY`** (1 Blocking, 2 Important, 3 Minor). All were accepted:
  1. (Blocking) The text of `S34.1a` removed the space between two words. The measured commands keep it: `S34.1a`.
  2. Escaped and quoted characters: `S34.1a`, `S34.2a`.
  3. A test that depends on the speed of the machine, and the timer: `S34.4e`, `T2`.
  4. (Minor) Reference commands for the exception: `S34.4d`.
  5. (Minor) The time limit covers the fallback: `S34.4c`.
  6. (Minor) `G5` and `G6` in `evidence/`: `T1`.

- **`challenge-r5` (`claude`, `2026-12-30`): `READY`** (0 Blocking, 2 Important, 3 Minor). The spec and tasks stay unchanged so that the receipt stays current. Notes for the build:
  1. `T1`: the cases of `S34.4e` run the hook as a child process with an external timeout of a little more than 5 s, and an expired timeout is a `FAIL`. On the baseline the check function that never returns and the repeated `docker` would otherwise hang the suite.
  2. `T1`, `S34.2c`: quoted text inside a heredoc body stays quoted, as in the shell. With `don't` before the line and `won't` after it, `G3` is inside a quoted string and gives `allow`. The rule for a line "alone" is for lines outside such quotes. A test records this case.
  3. `T2`, `S34.4d`: the reference command also leaves out the wrapper of `S34.3b`, such as `env -u FOO` before `grep -- --yolo f`. The list leaves out the injected errors of `S34.4c` and the inputs of `S34.4e`.
  4. `T4`: the ADR amendment also lists `env -iS`, `env -iC` and `exec -ca` as open forms.

- **`T1` (`2026-12-30`):** the table of cases is in a new file, `tests/guard_multiline.py`, which `tests/test_hooks.sh` runs, so that the comparison of `S34.4d` can import it. On the baseline `test_hooks.sh` gives `12 passed, 13 failed` and `test_review_specialists.sh` `43 passed, 2 failed`: every criterion of `S34.1`–`S34.3`, `S34.4c`, `S34.4e` and `S34.5a`, and the `if grep` case of `S34.4b`.

- **`T3` script (from `T2`):** `/home/fede/.config/ai-workflow-worktrees/apply_guard.py <checkout root>`, SHA-256 `5a2e9e6f78ce62fd44f5d867647349081d9ee66f5354f5900c1c73d6fe1eea18`. A reboot deleted the first copy in `/tmp`; this one has the same SHA-256. In a clone of this branch it edited both files, and a second run refused. In that clone, each suite in its own throwaway `HOME` after `sync-links`: `test_hooks.sh` `25 passed, 0 failed`; `test_infra_pack.sh` `3 passed`; `test_smart_bootstrap.sh` `16 passed`; `test_e2e_fixtures.sh` `26 passed`; `test_review_runner.sh` `99 passed`; `test_review_specialists.sh` `45 passed`; `test_review_gate.sh` `140 passed`; `test_devops_cloud_guardrails.sh` exit `0`.
- **`S34.4d` (`2026-12-30`):** `evidence/compare_guards.py` on 1,187 commands: 468 stricter, 6 weaker and accepted, 0 weaker and not accepted. `evidence/suite-commands.jsonl` has the 245 different commands that the three suites of `S34.4a` sent to the guard at `dc2fefa`. The accepted ones: four with a keyword or `env -u` before `echo` or `grep`, and two `--dry-run` options on the next line.
- **`S34.4e` (`2026-12-30`), one at a time, in seconds:** heredoc of short lines 0.83; `<<A` 0.27; heredoc inside heredoc 0.20; open quote with separators 1.01, with line breaks 1.01; `$(` 1.09; backticks 2.17; empty lines 1.44; comment lines 0.56; tool name repeated 3.07, by the time limit.

- **`T3` (`2026-12-30`):** applied and committed by the human in `5416f08`. Both files are identical to the output of the script in a clone.
- **`T4` regression (`2026-12-30`):** exit `0` at `fa15e80`, 34 suites and `verify_budgets.py`, each in a throwaway `HOME`; later commits change only this directory. The comparison of `S34.4d` on the committed guard gives the same result as in `T2`. On a busy machine three more kinds of `S34.4e` reached the time limit and gave `ask` in less than 3.2 s, which the criterion allows. `test_t0_rdd_env.sh` is left for the human after the merge.

- **`audit-r1` (`claude`, `2026-12-30`): `FAIL`** (`S34.2b` unmet; the general auditor and `security` report the same two defects). All findings were accepted, and each has a case that fails on `5416f08`:
  1. (Blocking) A `cd` after a heredoc changed the directory in which its body was checked. Bodies are now checked in the place of their line.
  2. (Blocking) Seven lines with `<<` in an arithmetic expression, or seven nested heredocs, passed the nesting limit, and the rest was dropped. `((...))` starts no heredoc, and text below the limit is checked in pieces.
  3. (NonBlocking) `zsh -o<name> -c`: both the text that the options name and the text after a plain `-c` are checked.
  4. (NonBlocking) The test of `S34.4c` now runs every prefix.
  5. (NonBlocking) A signal while the timer is cancelled gives `ask`.
- **`T6` script (from `T5`):** `/home/fede/.config/ai-workflow-worktrees/apply_guard_fix.py <checkout root>`, SHA-256 `c945211299fdbefb0aa059b953da9c2e11729d17e16d3ef5f725b6a9f86dba9c`. In a clone it applied once and refused the second time. There, `test_hooks.sh` `25 passed`, `test_infra_pack.sh` `3 passed`, `test_smart_bootstrap.sh` `16 passed`, `test_review_runner.sh` `99 passed`, `test_devops_cloud_guardrails.sh` exit `0`, `test_e2e_fixtures.sh` `26 passed` when it runs alone (next to other suites and unrelated work it passed its limit of 30 s). The comparison of `S34.4d`: 1,231 commands, 483 stricter, 6 weaker and accepted, 0 not accepted.
- **Random comparison (`evidence/fuzz_guards.py <baseline>.py <new>.py <seed>`, `2026-12-30`):** 140,523 random commands with seeds 11 to 14 gave 167 weaker decisions. In 155 the gated text is an argument of `echo`, `cat`, `grep` or `cd`. The other 12 were read one by one: the gated text is in a comment or in quotes, or a `cd` really changed the directory of `rm pre-tool-guard.py`, or it follows `2>&1`, an open form of section 6.

- **`T6` and `T7` (`2026-12-30`):** the human applied and committed the fix in `9b07af6`; the file is identical to the output of the script in a clone. The regression at that commit exits `0`: 34 suites and `verify_budgets.py`, each in a throwaway `HOME`. The comparison of `S34.4d` exits `0`: 1,231 commands, 483 stricter, 6 weaker and accepted, 0 not accepted.

- **`audit-r2` (`claude`, `2026-12-30`): `FAIL`** (`security` passes; every criterion is met; the general auditor reports one Blocking regression). Decisions:
  1. (Blocking, and `security`) A `cd` in a heredoc body or in a child shell changed the directory of later commands. Fixed: a path is checked against every directory that the command names. This is stricter, and the ADR says so.
  2. (NonBlocking) The fallback for an unreadable line repeated the first `cd`. The same fix covers it.
  3. (NonBlocking) `xargs env -S` lost the `xargs` marker. Fixed.
  4. (NonBlocking) A `#` in quotes nested in `"$(...)"` hides the rest of the line. The baseline does the same; the form is now in the open forms of the ADR.
- **Found while checking `T8`:** the guard did not look at a redirection on a `cd` command, so `cd` with its output sent to a protected file was allowed. The baseline has this gap on one line, and some multi-line forms went from `deny` to `allow`. The note above on the random comparison counted those as harmless, and that was wrong. Redirections are now checked before `cd`.
- **`T9` script (from `T8`):** `/home/fede/.config/ai-workflow-worktrees/apply_guard_dirs.py <checkout root>`, SHA-256 `fa47bdea5fc0a41cbc153613f809f8b2158a93556bd74e9f4d3462b5beeeb0c7`. In a clone it applied once and refused the second time. There, `test_hooks.sh` `25 passed`, `test_infra_pack.sh` `3 passed`, `test_smart_bootstrap.sh` `16 passed`, `test_e2e_fixtures.sh` `26 passed`, `test_devops_cloud_guardrails.sh` exit `0`. The comparison of `S34.4d`: 1,242 commands, 486 stricter, 6 weaker and accepted, 0 not accepted.
- **Comparison with bash (`evidence/oracle_guards.py <baseline>.py <new>.py <seed>`, `2026-12-30`):** bash runs random commands in a temporary directory, where the gated programs are stubs. With seeds 1 to 3, 33,656 commands ran and 8,597 reached a gated command. None of these went from stopped to `allow`; 1,071 went from `allow` to stopped; 60 are allowed by both guards. The 36 that the script prints use two open forms of the ADR: a redirection before the command, and `bash` with the name of a gated program as its script. The programs of `G5` and `G6` are not in this comparison.
- **Accepted:** `eval` with a redirection or with `bash -x` before a gated command, split by a joined line, goes from `ask` to `allow`. The same command on one line is `allow` on the baseline, which is the reference of `S34.4d`.

- **`T9` and `T10` (`2026-12-31`):** the human applied and committed the fix in `4927375`. In the first run of the verification command, the last suite failed its latency check (median 137.5 ms, limit 100 ms); the other four suites had passed. The same suite passed when it ran again (71.6 ms). In a direct comparison the guard of `main` takes 66 ms and this one 71 ms, so a busy machine is the likely cause. The regression at that commit exits `0`: 34 suites and `verify_budgets.py`, each in a throwaway `HOME`. The comparison of `S34.4d` exits `0`: 1,242 commands, 486 stricter, 6 weaker and accepted, 0 not accepted.

- **`audit-r3` (`claude`, `2026-12-31`): `FAIL`** (every criterion is reported as met; 2 Blocking regressions). Each input was given to both guards:
  1. (Blocking, and `security`) The list of directories grows as 2^n and drops new entries at 200. After eight relative `cd` commands, `cd` into `hooks` and the deletion of the guard go from `deny` to `allow`. Seven still give `deny`. The fix of `T9` added this.
  2. (Blocking) `env -S` with separate arguments loses their quotes, so `env -S bash -c '<G>'` goes from `ask` or `deny` to `allow`. The code before `T9` already joined them without quotes.
  3. (NonBlocking) An escaped quote in `$'...'` before `bash -c '<G>'` on one line gives `allow`, also on the baseline. It is not in the open forms of the ADR.

- **Decision of the human (`2026-12-31`):** one more fix and a fourth audit with `--force-round`. If that audit fails too, the design and the scope of this spec are reviewed instead of patched again.
- **`T12` script (from `T11`):** `/home/fede/.config/ai-workflow-worktrees/apply_guard_limits.py <checkout root>`, SHA-256 `7fb0be88f65f7308d0b65c3bcafac8a435e61a3e84754af9551067ffb8528ed2`. It covers all three findings of `audit-r3`:
  1. The list of directories and its limit are gone. For each protected path the guard counts how many of its parts the `cd` commands have named in order. The parts of any directory that can result are among them, so nothing is forgotten.
  2. `env -S` splits only its value and keeps the other arguments whole. The text is read as arguments of `env`, because `env -S '-u X' <G3>` had also gone from `ask` to `allow`; the audit did not report that form.
  3. In text that cannot be read, and below six levels of nesting, the words after `sh -c` are also checked as a command.
- **Checks of `T11` (`2026-12-31`), in a clone:** the script applied once and refused the second time. `test_hooks.sh` `25 passed`, `test_infra_pack.sh` `3 passed`, `test_smart_bootstrap.sh` `16 passed`, `test_e2e_fixtures.sh` `26 passed`, `test_devops_cloud_guardrails.sh` `6 passed` with a median latency of 73.5 ms. The comparison of `S34.4d`: 1,353 commands, 522 stricter, 6 weaker and accepted, 0 not accepted.
  - `evidence/combine_guards.py`: 480,810 combinations of wrappers and `cd` commands, 0 weaker than the baseline. The guard of `4927375` has 18,538 weaker ones in the same list, so the script does find this kind of defect.
  - `evidence/oracle_guards.py`, now with `env -S` and with many `cd` commands: seeds 11 and 12 against the baseline and seed 13 against `4927375`. Of 16,252 commands, 3,575 reached a gated command and none went from stopped to `allow`. The 34 that both guards allow use the two open forms already noted for `T8`.
  - `evidence/fuzz_guards.py` against `4927375`, seed 21: 65,193 commands, 0 weaker.

- **`T12` and `T13` (`2026-12-31`):** the human applied and committed the fix in `d789770`; the file is identical to the output of the script in the clone. The regression at that commit exits `0`: 34 suites and `verify_budgets.py`, each in a throwaway `HOME`; the median latency of the hook is 70.4 ms. The comparison of `S34.4d` exits `0`: 1,353 commands, 522 stricter, 6 weaker and accepted, 0 not accepted. `evidence/combine_guards.py` exits `0`: 480,810 commands, 0 weaker.
  - The first run of the regression failed in `test_packs_upgrade.sh`, `S7.3(a)`, and stopped before the last two suites. The expected text was in the output. That test pipes `printf` into `grep -q` with `pipefail`, and `grep` may close the pipe first, which gives status 141. The same line failed 70 times in 30,000 runs under load. The test is older than this spec and does not use the guard. Fixing this pattern in the test suites is a separate change.

- **`audit-r4` (`claude`, `2026-12-31`, forced by the human): `FAIL`** (every criterion is reported as met; 1 Blocking from `security`, 3 NonBlocking). Each input was given to both guards, and all four are confirmed:
  1. (Blocking) One flag means both "a quote is open" and "an earlier part could not be read". After a line with `eval`, a correctly quoted last line is split without its quotes. Two ordinary forms with a quoted path go from `deny` and `ask` to `allow`. The fix of `T6` added this.
  2. A `#` in the value of `env -S` drops the arguments after it: `ask` or `deny` to `allow`.
  3. A quoted `;;` as an argument splits the command: `deny` to `allow`. The baseline already allows a quoted `;`.
  4. After a `cd` into the installed `hooks/`, every later write is denied, also in another directory: `allow` to `deny`.
  No fix is written. As agreed before this round, the design and the scope are reviewed now. Proposal for the human: keep the reader of the baseline unchanged, add the new one next to it, and give the stricter decision of the two. Then no decision can be weaker than on the baseline. The six accepted weaker decisions of `S34.4d` would be given up, so `spec.md` changes and needs a new approval.

- **Second design (`2026-12-31`):** the human accepted the proposal above. `spec.md` is a `Draft` again. A prototype in memory gave these results, without a change to the guard. It combined the guard of the Baseline Commit with the one of `d789770`, in which the state of the quotes has its own variable. Variant A keeps the directory counters of `T12`; variant B follows `cd` as the Baseline Commit does.

  | Check | Variant A | Variant B |
  | :--- | :--- | :--- |
  | Table cases (944) that differ from the expected decision | 1 | 13 |
  | Of these, weaker than the Baseline Commit | 0 | 0 |
  | Blocking inputs of `audit-r4`, and the `#` and `;;` inputs | as the baseline | as the baseline |
  | False denial after leaving `hooks/` | remains | gone |
  | Short command, both readers | 0.11 ms | 0.12 ms |

  The 12 further differences of variant B are combinations of several `cd` commands that the Baseline Commit allows too. Variant B was chosen: the counters caused or continued the findings of `audit-r2` to `audit-r4` about directories, and with the first reader as a floor they are not needed.
  Times for 200,000 characters, first reader + second reader: backticks 1.73 s + 2.01 s; open quote with line breaks 0.81 s + 1.01 s; `$(` 0.88 s + 0.93 s; empty lines 0.73 s + 1.30 s.

- **`challenge-r6` (`claude`, `2026-12-31`): `READY`** (0 Blocking, 3 Important, 5 Minor and a list of unverified claims). All were accepted. The Important ones change criteria, so the challenge runs again:
  1. The checks of the second reader were not defined: section 1, `S34.1c`, `R6`. A third prototype (variant C) sends the commands of the new reader through the checks of the Baseline Commit and adds one check of redirections on `cd`. It gives the same 13 differences as variant B, so the checks exist only once.
  2. The scripts did not compare every random command, and the inputs of the audits were not in a file: `S34.4d` part 2, `T14`.
  3. A comparison that ignores names could accept a first reader that calls the second one: `S34.4d` part 1, `T14`.
  4. (Minor) A `deny` of the first reader when the second one fails: `S34.4e`, `T14`.
  5. (Minor) Which new cases fail on `d789770`: `T14`.
  6. (Minor) Rollback in one step: section 5.
  7. (Minor) Each further audit needs `--force-round` from the human: exit criterion in `tasks.md`.
  8. (Minor) Review suites in the verification of `T14` and `T15`: they use the command of `T3`.

- **`challenge-r7` (`claude`, `2026-12-31`): `READY`** (0 Blocking, 3 Important, 4 Minor). The spec and tasks stay unchanged so that the receipt stays current. These notes are part of the build and its acceptance:
  1. `T14`: the check of redirections on `cd` compares the target as written, without a directory. A relative target after an earlier `cd` stays open: the table has a case that records it, and `T16` adds it to the ADR.
  2. `T14`: the test of prefixes and fragments of `S34.4c` calls each reader with the shared checks directly, without the error handling. A second reader patched to raise on one prefix must make that test fail.
  3. `T14`: `check_floor.py` and every script of `S34.4d` exit `0` on the guard in the clone before the human gets the script. This file records the output, the seeds and the numbers of commands.
  4. `T14`: the second reader adds the whole-command piece once, and `S34.4e` gets the kind "many lines that only `shlex` rejects".
  5. `T14`: `long_test_commands()` in `tests/guard_multiline.py` defines the five commands of `S34.4c`, and they also contain the single cases of `S34.1`–`S34.3`.
  6. `T14`: each line of `evidence/audit-inputs.jsonl` names its audit round and finding, with at least one line per finding of this file.
  7. `T14`: if the commit would pass 400 lines, the evidence scripts get their own commit.

- **`T15` script (from `T14`):** `/home/fede/.config/ai-workflow-worktrees/apply_guard_floor.py <checkout root>`, SHA-256 `7ebfff34a6db3f791e81a6921513fa5696029d9426b485777fa40d51e7e390bc`. It takes the guard of the Baseline Commit with `git show` and adds the second reader, so `git diff 26a2132 -- hooks/pre-tool-guard.py` shows 316 added lines and 5 changed ones. It refuses when the present file is not the one of `d789770`.
- **Checks of `T14` (`2026-12-31`), in a clone, against the guard of the Baseline Commit.** The script applied once and refused the second time. All of these exit `0`:
  - `evidence/check_floor.py`: 51 names compared, all equal and bound once. It exits `1` on `d789770` and noticed 13 of 13 changed guards: a constant, a check, both calls from the first reader to the second one, a second assignment, a second function, an assignment inside `if`, a mutated constant, `global`, `globals()`, a patched module, a shadowed builtin and a changed signature.
  - `evidence/compare_guards.py`: 1,362 commands, 512 stricter, 0 weaker. On `d789770` the same list has 13 weaker ones.
  - `evidence/combine_guards.py`: 480,810 commands, 55,216 stricter, 0 weaker.
  - `evidence/oracle_guards.py`, seeds 1, 2 and 3, 5,000 commands each: 0 weaker. bash reached a gated command in 1,165, 1,079 and 1,133 of them; both guards allow 25, 29 and 19 of these.
  - `evidence/fuzz_guards.py`, seed 4, 20,000 commands: 0 weaker.
  - The suites of `T3`: `test_infra_pack.sh` `3 passed`, `test_smart_bootstrap.sh` `16 passed`, `test_e2e_fixtures.sh` `26 passed`, `test_review_runner.sh` `99 passed`, `test_review_specialists.sh` `45 passed`, `test_review_gate.sh` `140 passed`, `test_hooks.sh` `26 passed`, `test_devops_cloud_guardrails.sh` `6 passed`, with a median latency of 54.8 ms.
  - Eleven cases of the table fail on `d789770`. Besides those that `T14` names, two are a quoted path with a space after an unreadable line, and one records the open form of a relative target on `cd`.
- **`S34.4e` with two readers (`2026-12-31`), in seconds, up to four at a time:** heredoc of short lines 2.26; `<<A` 0.83; heredoc inside heredoc 0.95; comment lines 1.19; lines that only `shlex` rejects 1.82. These reach the time limit and ask after 3.1: open quote with separators, open quote with line breaks, `$(`, backticks, empty lines, and the tool name repeated.

- **`T15` and `T16` (`2026-12-31`):** the human applied and committed the guard in `09e584a`; the file is identical to the output of the script in the clone. The documentation follows in `d899d56`. At that commit all of these exit `0`: the regression, with 34 suites and `verify_budgets.py`, each in a throwaway `HOME`, and a median latency of 56.1 ms; and every script of `S34.4d`, with the same numbers as in `T14` and 0 weaker decisions. No run had to be repeated.

- **`audit-r5` (`claude`, `2026-12-31`, forced by the human): `PASS`** (every criterion met, 0 Blocking, 2 NonBlocking; `security` has no findings). Both findings were confirmed. They are open forms, which the Baseline Commit allows too. The ADR lists them since the documentation fix after the merge, which also makes the receipt of the audit stale:
  1. A gated command in `{ ...; }` on a line that `shlex` rejects.
  2. A command string in ANSI-C quotes, as in `bash -c $'...'`.
- **Gentle AI review after the merge (`2026-12-31`):** approved, 0 blocking and 6 informational findings. The findings about the ADR, `S34.4c` and this file are fixed. One stays as a follow-up: `shell_command_strings` in the guard reads `SHELL_OPTIONS` by bare positions instead of named fields.
- **Other follow-ups:** `printf` piped into `grep -q` with `pipefail` makes several test suites unstable under load (see `T13`); and `ai-workflow spec phase` has no way back to `Challenge`.

- **Phase (`2026-12-31`):** `ai-workflow spec phase` has no way back from `Verify` or `Build` to `Challenge`, so the header says `Build` while `spec.md` is a `Draft`. `T14` does not start before a `READY` challenge of the present text and `Status: Approved` by the human. The missing transition is a follow-up for the tool.

### Parent Evidence (`2026-12-30`)

Reviewers must not call MCP tools or read `.git/`; use this evidence instead.

- **Baseline Commit:** `main` was at `26a2132b887686624ec23a8ff5f6152c2ad5fc33` with a clean tree. Only the three files of this spec are new.
- **`A1`, `A2`:** `evaluate_command` of the baseline, called on strings from Python. `G5` was not sampled, because the guard denies shell commands that contain it. "All" means `G1`, `G2`, `G3`, `G4`:

  | Form | Baseline decision |
  | :--- | :--- |
  | Each `G` command alone on one line | as in the table of `spec.md` |
  | Backslash + line break before the second word, next line indented | `allow` for all and for `G6`; `deny` for a `kubectl` deletion |
  | `git pu\` + line break + `sh`, plain and in double quotes | `allow` |
  | Redirection or `tee` with the protected path on the next line | `allow` |
  | `&&`, `\|\|`, `\|`, `\|&`, `;`, `&`, `;;`, `)` or an empty line, then a line break | `allow` for all; `deny` for `G6` and `kubectl` |
  | `true # note`, line break, `G3` or `G4` | `allow` |
  | `# don't`, line break, `G1` or `G3` | `ask` |
  | `echo a#b; ` + `G3` | `allow` |
  | `cd hooks &&`, line break, `rm pre-tool-guard.py` | `allow` |
  | Heredoc body with one apostrophe, then `G3` or `G4` | `allow` |
  | `echo $((1<<2))`, line break, `G3` | `allow` |
  | `echo don't; ` + `G3` | `allow` |
  | `if`, `then`, `do`, `else`, `elif`, `while`, `until`, `!`, `coproc` before `G1`, `G3`, `G4` | `allow` |
  | `env -u`, `env --unset`, `env -C`, `env -S`, `exec -a` with `G1` | `allow` |
  | `bash -euc '<G1 or G3>'`, `dash -c '<G3>'`, `bash -c -e '<G3>'` | `allow` |
  | `bash -m install.sh --with-hooks`, reported by the replay of Spec 032 | `ask`: this report does not reproduce |

- **`A3`:** a scratch prototype changed 155 lines of the guard. In a comparison of 178 strings no decision was weaker than on the baseline. In a copy of the repository without `.git`, with the prototype: `test_hooks.sh` `11 passed, 0 failed`; `test_infra_pack.sh` `3 passed, 0 failed`; `test_smart_bootstrap.sh` `16 passed, 0 failed`; `test_e2e_fixtures.sh` `26 passed, 0 failed`; `test_review_runner.sh` `99 passed, 0 failed`. `test_devops_cloud_guardrails.sh` failed only `S15.2`, which runs `git diff`; it fails in the same way in an unchanged copy without `.git`.
- **Known difference of the prototype:** it reads the command string of `sh -c` only among the options, so `bash script.sh -c '<G3>'` would change from `ask` to `allow`. `S34.4a` forbids that.
- **Speed:** a command of 192,040 bytes with a heredoc took 0.51 s on the baseline and 0.75 s with the prototype.
- **Checks after `challenge-r1`** (baseline -> prototype):
  - `do echo <kubectl deletion>` and `if grep '<kubectl deletion>' f`: `deny` -> `allow`, the exception of `S34.4d`.
  - `git commit -m "$(cat <<'EOF' ...)"` with a line `G3`: without parentheses `ask` -> `ask`, after an empty line `allow` -> `ask`; with `fix(hooks): x`, `allow` -> `allow`. A sentence that mentions `git push`: `allow` -> `allow`.
  - `/usr/bin/env` and `/usr/bin/sudo` before `G3`: `allow` -> `allow`; the prototype does not cover them, `S34.3b` does.
  - `bash -c -- '<G3>'`, heredoc without an end, `((x<<2))`, `<<\EOF`, `<< EOF`, `<<END-1`: `allow` -> `ask`. `bash -eo pipefail -c '<G3>'`: `ask` -> `ask`.
  - `env -iu`, `env -C hooks rm pre-tool-guard.py`, `su -c`, `find -exec`, and the case of `R2`: `allow` -> `allow`.
  - Truncated inputs and every prefix of six commands: no exception in either version.
  - 200,000 characters of eleven kinds: at most 2.09 s on the baseline and 2.26 s with the prototype, both for repeated backticks.
- **Checks after `challenge-r2`** (baseline -> prototype), each with `G1`, `G3` and `G4`:
  - The four forms with parentheses and line breaks of `S34.1b`: `allow` -> decision of the table. `true && (G)`, `$(` + line break and `{` + line break: decision of the table in both.
  - `bash` and `sh` heredoc bodies with `true &&` + line break, a comment line before, or `if true; then G; fi`: `allow` -> decision of the table. With a backslash: the same, except `G4`, which is denied in both.
  - A body line that ends in a backslash before the delimiter, quoted or not: decision of the table in both.
  - `echo $'don\'t'` before and `echo 'x'` after, on one line or three: `allow` -> decision of the table.
  - `/usr/bin/timeout 5` and `/usr/bin/nohup`: `allow` in both; the prototype does not cover them, `S34.3b` does.
  - `if grep -q -- --yolo f; then` + `echo y` + `fi`: `deny` -> `allow`. The other cases of `S34.4b`: `allow` in both.
- **Checks after `challenge-r3`** (baseline -> prototype), with `G1`-`G4` and `G6`:
  - A backslash before each word, indented or not: the prototype always gives the decision of the table. The baseline gives `allow`, except: `G2` before words 3 and 4 without indent, `G3` before words 3 and 4, and `G4` without indent.
  - `true && \` + line break: `allow` -> decision of the table, except `G6`, which is denied in both.
  - `kubectl apply -f k8s/ \` + line break + `--dry-run=client`: `deny` -> `allow`. `./install.sh --with-hooks \` + line break + `--dry-run`: `ask` -> `allow`.
  - `echo x >| <protected path>` and `>&`: `allow` in both.
  - `echo $(true)` + a tool name repeated on one line: 20,000 characters took 0.9 s to 3.0 s; 40,000 took 3.3 s to more than 8 s; 200,000 more than 8 s, in both versions. A `SIGALRM` handler that raises an exception did stop the pattern search.
- **Checks after `challenge-r4`** (baseline -> prototype), with `G1`-`G4` and `G6`:
  - The escaped and quoted forms of `S34.2a`, and `echo a\\` + line break: decision of the table in both.
  - `git\` + line break + `push origin main`: `allow` in both.
- **`S34.5a`:** found by `audit-r1` of Spec 032 and confirmed by reading `render_report` in `bin/lib/review_runner.py`: it calls `.replace("REVIEW_VERDICT:", "REVIEW_VERDICT")` once.

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | claude | sonnet | 05694bc5-e9bb-45a5-912e-7dba0e469336 | - | 2026-12-30 |
| challenge-r2 | claude | sonnet | 6b34f2de-1bdc-4899-9a3e-3f80d447f46a | - | 2026-12-30 |
| challenge-r3 | claude | sonnet | 5833dd4b-aae0-4c56-a276-49505eb6fd0e | - | 2026-12-30 |
| challenge-r4 | claude | sonnet | 40ca651e-ff5b-4acc-a48f-a7b4c5148dec | - | 2026-12-30 |
| challenge-r5 | claude | sonnet | 1b7bb119-0f21-4855-a45f-c36597dbc6d4 | - | 2026-12-30 |
| audit-r1-security | claude | opus | 1c0766df-9f1f-446f-aacd-2ce83b3e0d52 | - | 2026-12-30 |
| audit-r1 | claude | opus | c10c5a80-7d4a-4db5-89fe-7f5cd337bc0b | - | 2026-12-30 |
| audit-r2-security | claude | opus | 318ccd81-3105-4533-a8ee-2fc614e7063c | - | 2026-12-30 |
| audit-r2 | claude | opus | 0036696f-52f8-4118-a939-888aa15ec4f8 | - | 2026-12-30 |
| audit-r3-security | claude | opus | 490f3915-11bf-4ce2-b1e9-3738f5cc6960 | - | 2026-12-31 |
| audit-r3 | claude | opus | 07e4f7ab-6ba8-4282-b5b9-ad8a5c0cb73b | - | 2026-12-31 |
| audit-r4-security | claude | opus | 2ee85325-30a0-42df-8db5-3fc9a4ce21b0 | - | 2026-12-31 |
| audit-r4 | claude | opus | 9cf82d54-09d9-4433-9570-0b547b2464a9 | - | 2026-12-31 |
| challenge-r6 | claude | sonnet | c4b7599f-6655-4e26-ab71-5f2ef069081e | - | 2026-12-31 |
| challenge-r7 | claude | sonnet | 86bd05b7-4fa3-4e56-ad85-7a8858496fbf | - | 2026-12-31 |
| audit-r5-security | claude | opus | d2a3e114-e169-4c83-af25-18e983116dfa | - | 2026-12-31 |
| audit-r5 | claude | opus | 5bfb7bcb-f4e6-495c-a91d-51b9d5748d8f | - | 2026-12-31 |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | architect/spec-challenge@v4 | - | sonnet | - | READY |
| challenge-r2 | architect/spec-challenge@v4 | - | sonnet | - | NOT_READY |
| challenge-r3 | architect/spec-challenge@v4 | - | sonnet | - | READY |
| challenge-r4 | architect/spec-challenge@v4 | - | sonnet | - | NOT_READY |
| challenge-r5 | architect/spec-challenge@v4 | - | sonnet | - | READY |
| audit-r1-security | reviewer/security-audit@v2 | - | opus | - | FAIL |
| audit-r1 | reviewer/adversarial-diff-review@v7 | - | opus | - | FAIL |
| audit-r2-security | reviewer/security-audit@v2 | - | opus | - | PASS |
| audit-r2 | reviewer/adversarial-diff-review@v7 | - | opus | - | FAIL |
| audit-r3-security | reviewer/security-audit@v2 | - | opus | - | FAIL |
| audit-r3 | reviewer/adversarial-diff-review@v7 | - | opus | - | FAIL |
| audit-r4-security | reviewer/security-audit@v2 | - | opus | - | FAIL |
| audit-r4 | reviewer/adversarial-diff-review@v7 | - | opus | - | FAIL |
| challenge-r6 | architect/spec-challenge@v4 | - | sonnet | - | READY |
| challenge-r7 | architect/spec-challenge@v4 | - | sonnet | - | READY |
| audit-r5-security | reviewer/security-audit@v2 | - | opus | - | PASS |
| audit-r5 | reviewer/adversarial-diff-review@v7 | - | opus | - | PASS |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-12-30` | `fede` | A spec for multi-line commands in the guard, before Spec 033 | The guard is what makes the human gates mechanical | `spec.md` section 1 |
| `2026-12-30` | `fede` | Claude runs the challenge and the audit | The Gemini quota is almost used up; the audit needs a human confirmation | `A6` |
