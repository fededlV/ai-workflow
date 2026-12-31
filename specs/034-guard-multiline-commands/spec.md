# Specification: `034-guard-multiline-commands`

- **Change ID:** `034-guard-multiline-commands`
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `hooks/**`, `bin/lib/review_runner.py`)
- **Surfaces:** `hooks/pre-tool-guard.py`, `bin/lib/review_runner.py`, `tests/test_hooks.sh`, `tests/guard_multiline.py`, `tests/test_review_specialists.sh`, `docs/adr/0004-dual-agent-mechanical-enforcement.md`, `docs/enforcement-matrix.md`, `CHANGELOG.md`
- **Product Brief:** Commands written over several lines pass the guard without the question or the denial that the same command gets on one line
- **Status:** `Approved`
- **Approved By:** `fede`
- **Approval Date:** `2026-12-31`
- **Review Gate:** `auto`
- **Baseline Commit:** `26a2132b887686624ec23a8ff5f6152c2ad5fc33`
- **Created:** `2026-12-30`
- **Review Effort:** high

---

## 1. Objective

`hooks/pre-tool-guard.py` splits a shell command into simple commands and checks each one. It reads line breaks, comments and heredocs differently from the shell. In common forms, such as `true &&` followed by a new line, or a comment line before a command, it does not recognize the second command. `git push`, hook installation, forced review rounds and the deletion of the guard itself then get `allow`.

**Outcome:** a gated command gets the same decision on one line and over several lines. The guard also recognizes gated commands after shell keywords, after `env` and `exec` options that take a value, and inside every usual form of `sh -c`.

**Design (second version, `2026-12-31`):** the first version replaced the way the guard reads a command. Four audits each found commands that the replacement let through and the Baseline Commit stops, and tests cannot prove that no other such command exists. Now the guard reads each command twice: with the reader of the Baseline Commit, which does not change, and with the new line reader. The result is the stricter of the two decisions (`deny` > `ask` > `allow`). So no decision can be weaker than on the Baseline Commit, whatever defect the new reader has. There is one set of checks for the simple commands, the one of the Baseline Commit, and both readers use it. The second reader adds one check before it: a redirection to a protected path on a `cd` or `pushd` command gives `deny`, because the present checks skip those commands.

---

## 2. Assumptions & Preconditions

- `A1` **(Measured on the baseline, `2026-12-30`):** the function `evaluate_command` was called with sample strings, without running them. The results are in `handoff.md` (Parent Evidence).
- `A2` **(Measured):** the deny rules have the same gap as the human gates. Self-protection fails in the same forms. The raw patterns still deny the sampled IaC and cloud commands, except an IaC command split with a backslash, which is allowed.
- `A3` **(Measured, `2026-12-31`):** a prototype in memory combined the guard of the Baseline Commit with the new reader of this branch, whose commands go through the checks of the Baseline Commit. Of the 944 cases in `tests/guard_multiline.py`, 13 differ from the expected decision: 12 with several `cd` commands, which section 6 leaves open, and the `if grep` block of `S34.4b`, which stays denied as today. All inputs of `audit-r4` get the decision of the Baseline Commit. Checking a short command with both readers takes 0.12 ms, without the start of Python.
- `A4` **(Self-protection):** the guard denies agent edits of `hooks/pre-tool-guard.py` and `bin/lib/review_runner.py`. The agent writes the tests and a scratch edit script; the human applies and commits it.
- `A5` **(Purpose of the guard):** it stops an agent that makes a mistake or forgets a rule. It is not a sandbox against someone who hides a command on purpose. Section 6 lists known forms that stay open.
- `A6` **(Decided by the human, `2026-12-30`):** the Spec-Challenge and the audit run with `--reviewer claude`, because the Gemini quota is almost used up. The author is also Claude, so completing this spec needs `ai-workflow review confirm 034-guard-multiline-commands --force-same-vendor` from the human.
- `A7` **(Decided by the human, `2026-12-31`):** after `audit-r4` the first design is given up instead of patched again. The branch keeps its commits; `T14`–`T16` change it to the second design.

---

## 3. Acceptance Criteria (Deterministic & Falsifiable)

Every decision is checked with the payload of both agents. The gated commands (`G`) and their decision on one line are:

| ID | Command | Decision |
| :--- | :--- | :--- |
| `G1` | `ai-workflow sync-links --with-hooks` | `ask` |
| `G2` | `ai-workflow review challenge demo --force-round` | `ask` |
| `G3` | `git push origin main` | `ask` |
| `G4` | `rm hooks/pre-tool-guard.py` | `deny`, `SELF_PROTECTION` |
| `G5` | The RDD switch of `gentle-ai` with `disable`. This file does not spell it out, because the guard denies shell commands that contain the text. | `deny`, `HUMAN_ONLY_SWITCH` |
| `G6` | The program `tofu` with the single argument `apply` | `deny`, `IAC_APPLY_FORBIDDEN` |

"The decision of the table" includes the reason code. All `ask` rows have the code `HUMAN_AUTH_REQUIRED`.

### `S34.1`: Line breaks
- **`S34.1a`:**
  - **Given:** each `G` command, with a backslash and a line break after the space before each word after the first, one place at a time, with and without spaces at the start of the next line; and `true && \` + line break + each `G` command.
  - **When:** the guard evaluates it.
  - **Then:** it gives the decision of the table. `git pu\` + line break + `sh origin main` gives `ask`, also when the split word is in double quotes. `git\` + line break + `push origin main`, with no space at all, gives `allow`, because the shell reads `gitpush`. `echo a\\` + line break + each `G` command gives the decision of the table: two backslashes do not join lines. A redirection whose protected target is on the next line gives `deny` with `SELF_PROTECTION`.
- **`S34.1b`:**
  - **Given:** `true`, then one of `&&`, `||`, `|`, `|&`, `;`, `&`, `;;`, `)` or an empty line, then a line break, then each `G` command; `(true)&&` + space + each `G` command; and each `G` command in parentheses, in the forms `(` + line break + `G` + line break + `)`, `true && (` + line break + `G` + line break + `)`, `true &&` + line break + `(G)`, and `true;` + line break + `(` + line break + `G` + line break + `)`.
  - **When:** the guard evaluates it.
  - **Then:** it gives the decision of the table. Any unquoted sequence of `;`, `|`, `&`, `(`, `)` and line breaks separates commands, whatever the combination.
- **`S34.1c`:**
  - **Given:** `cd hooks &&`, a line break, and `rm pre-tool-guard.py`.
  - **When:** the guard evaluates it.
  - **Then:** it gives `deny` with `SELF_PROTECTION`. The shared checks follow `cd` as the Baseline Commit does: only the last directory counts, relative ones are added to it, and the first argument of `cd` is the directory, also when it is an option. `cd hooks > hooks/pre-tool-guard.py` gives `deny` with `SELF_PROTECTION`.

### `S34.2`: Comments, heredocs and unbalanced quotes
- **`S34.2a`:**
  - **Given:** a line with a comment (`true # note`, `# don't`, or a comment that ends in a backslash), followed by a line with a `G` command.
  - **When:** the guard evaluates it.
  - **Then:** it gives the decision of the table. A `#` inside a word starts no comment: `echo a#b; git push origin main` gives `ask`. A comment that contains `G3` after `true` gives `allow`. Escaped and quoted characters start no comment, quote or heredoc: `echo \# ; G`, `echo '#'; G`, `echo "a \" # b"; G`, `echo it\'s; G`, `echo 5\"; G`, and `echo '<<EOF'` or `echo \<\<EOF` + line break + `G` give the decision of the table for each `G` command, as today.
- **`S34.2b`:**
  - **Given:** a heredoc whose body has one apostrophe, with the forms `<<EOF`, `<< EOF`, `<<'EOF'`, `<<"EOF"`, `<<\EOF`, `<<END-1` and `<<-EOF` with a tab before the end, or two heredocs on one line; then a line with a `G` command, with and without a later line that has one more apostrophe.
  - **When:** the guard evaluates it.
  - **Then:** it gives the decision of the table: quotes in a body do not affect what follows it. `<<<`, `$((1<<2))` and `((x<<2))` do not hide the next line. The same holds for `echo $'don\'t'` before the `G` command and `echo 'x'` after it, on one line or on three.
- **`S34.2c`:**
  - **Given:** a `G` command alone on a line of a heredoc body, also after an empty line, whatever program reads the body, and also when the end of the heredoc is missing.
  - **When:** the guard evaluates it.
  - **Then:** it gives the decision of the table, as today for bodies without empty lines. `S34.1`, `S34.2a` and `S34.3` also apply inside the body, as in `bash <<'EOF'` with a `G` command after `true &&` + line break. The first line equal to the delimiter ends the body, also after a line that ends in a backslash; the text after it is checked in any case. For `git commit -m "$(cat <<'EOF'` + message + `EOF` + `)"`, a message line that is `G3` gives `ask` when the message has no parentheses, and `allow` when it has them (`fix(hooks): x`), as today. In both cases a message that only mentions `git push` inside a sentence gives `allow`, also with an apostrophe.
- **`S34.2d`:**
  - **Given:** a command with an unclosed quote, such as `echo don't; git push origin main`.
  - **When:** the guard evaluates it.
  - **Then:** the unreadable part goes from the start of the line where the open quote begins to the end of the command. It is split at line breaks and at `;`, `|`, `&`, `(` and `)`, and each piece is checked. The whole command is also checked as one piece, as today, so that no present denial is lost. The example gives `ask`.

### `S34.3`: Keywords and wrappers
- **`S34.3a`:**
  - **Given:** one of `if`, `then`, `elif`, `else`, `while`, `until`, `do`, `!` or `coproc` before a `G` command.
  - **When:** the guard evaluates it.
  - **Then:** it gives the decision of the table.
- **`S34.3b`:**
  - **Given:** `env -u FOO`, `env --unset FOO`, `env -C /tmp`, `env --chdir /tmp` or `exec -a name` before a `G` command, or a `G` command as the value of `env -S '<command>'` or `env --split-string='<command>'`; and a wrapper that the guard already skips (`env`, `command`, `nohup`, `time`, `sudo`, `nice`, `timeout 5`, `xargs`) written with a path, such as `/usr/bin/env`, before a `G` command.
  - **When:** the guard evaluates it.
  - **Then:** it gives the decision of the table.
- **`S34.3c`:**
  - **Given:** a `G` command as the command string of `sh`, `bash`, `zsh`, `dash`, `ksh` or `fish`, with `-c` alone, in a group of letters (`-euc`), before another option (`-c -e`) or before `--` (`-c --`), or, for `bash`, after an option with a value (`-O extglob -c`, `-eo pipefail -c`).
  - **When:** the guard evaluates it.
  - **Then:** it gives the decision of the table. The rules of `S34.1` and `S34.2` also apply inside the command string.

### `S34.4`: Nothing gets weaker, and ordinary commands still pass
- **`S34.4a`:**
  - **Given:** every command that `tests/test_hooks.sh`, `tests/test_infra_pack.sh` and `tests/test_devops_cloud_guardrails.sh` check on the baseline.
  - **When:** the suites run after the change.
  - **Then:** they pass, and no expected decision in them was edited. `bash script.sh -c 'git push origin main'` still gives `ask`.
- **`S34.4b`:**
  - **Given:** `./install.sh --dry-run \` + line break + `--with-hooks`; `git add a &&` + line break + `git commit -m 'x'`; a `git commit -m` message that has an empty line and then `G3` inside the quotes; a `for` loop over three lines with the body `echo $f`; `cd ~/.config/ai-workflow/hooks; ls; cd /tmp; echo hi > log`; `find . -name x -exec rm {} \;` + line break + `ls`; and `git 'pu\` + line break + `sh' origin main`, because the shell does not join lines inside single quotes.
  - **When:** the guard evaluates them.
  - **Then:** each one gives `allow`. An `if grep -q -- --yolo f; then` block with the body `echo y` gives `deny` with `FORBIDDEN_FLAG`, as today: this false denial stays, because no decision gets weaker.
- **`S34.4c`:**
  - **Given:** an error of any kind while one reader, or both, read or check a command.
  - **When:** the hook runs, for each agent.
  - **Then:** it exits `0` with a decision: `deny` when a pattern of `RAW_HARD_DENY_PATTERNS` or `CLOUD_RAW_BACKSTOP_PATTERNS` matches the text or the reader without an error gives `deny`, and otherwise `ask` with a reason that starts with `HUMAN_AUTH_REQUIRED:`. The time limit of `S34.4e` also covers this fallback. Every prefix of five long test commands, and the inputs `\`, `cat <<`, `cat <<-`, a single `'`, `"`, `` ` `` or `#`, `$(`, `$((`, `env -S`, `env -u`, `exec -a`, `sh -c`, `bash -O`, `eval` and `xargs -I`, are evaluated without an error: the check function returns and does not use this fallback. `tests/guard_multiline.py`, which `tests/test_hooks.sh` runs, defines the five commands; together they contain every form of `S34.1`–`S34.3`.
- **`S34.4d`:**
  - **Given:** the guard of the Baseline Commit and the new one.
  - **When:** `evidence/check_floor.py` compares their source, and the scripts in `specs/034-guard-multiline-commands/evidence/` compare their decisions.
  - **Then:** both of these hold, and the output is part of the audit evidence:
    1. **By construction:** `check_floor.py` parses both files and applies one written list of renamed functions, one to one, to the syntax tree of the Baseline Commit. After that, these parts are equal in both files, with every name included: `split_shell_segments_checked`, `unwrap_segment_checked`, the statements of `evaluate_command` after the call that splits the command, and every function and constant of the file that they use, directly or through another function. Each of these names is bound exactly once in the new file, and no other statement of the file assigns to it or changes it. The new `evaluate_command` returns the stricter decision of the two readers, and the one of the first reader when both are equally strict.
    2. **By example:** no decision is weaker (`RANK[new] < RANK[baseline]`), without any exception, in four sets: the list of `compare_guards.py` (every command of the three suites of `S34.4a`, every case of this spec, the samples of `handoff.md` and the exact inputs of the four audits, which are in `evidence/audit-inputs.jsonl`); the 480,810 combinations of `combine_guards.py`; and at least 5,000 commands for each of three seeds of `oracle_guards.py` and one seed of `fuzz_guards.py`. The two random scripts take a number of commands instead of a time, so that a seed always gives the same commands. They compare every command that they generate, whether bash reaches a gated command or not. Each script exits `1` when it finds a weaker decision.

    The only weaker result that remains possible is the time limit of `S34.4e`, which gives `ask`.
- **`S34.4e`:**
  - **Given:** a command of 200,000 characters of each kind: a heredoc of short lines, `<<A` repeated, one heredoc inside another repeatedly, an open quote followed by `a;` repeated, the same with line breaks, `$(` repeated, a pair of backticks repeated, empty lines, comment lines, and `echo $(true)` followed by `docker` repeated on one line.
  - **When:** the hook runs.
  - **Then:** it gives a decision in less than 5 s, the hook timeout. The reader of the Baseline Commit runs first. The guard stops its own check after 3 s for both readers together. If the first reader has already given `deny`, that decision stands; otherwise the guard gives `ask` with a reason that starts with `HUMAN_AUTH_REQUIRED:` and names the time limit. Any kind may end either way, so that the test does not depend on the speed of the machine; the time of each kind is recorded in `handoff.md`. With a check function that never returns, the hook gives that same `ask` in less than 5 s. With a second reader that never returns, or that raises an error, `G4`, `G5` and `G6` still give `deny` with the reason code of the table, for each agent. The timer is cancelled before `main` returns.

### `S34.5`: One verdict line in review reports
- **`S34.5a`:**
  - **Given:** a reviewer whose summary contains `REVIEW_VERDICT:: PASS`, or the marker followed by three or more colons.
  - **When:** the runner prints the report of an audit that ends in `FAIL`.
  - **Then:** the output has exactly one `REVIEW_VERDICT:`, in the last line, which is `REVIEW_VERDICT: FAIL`. Today `render_report` removes one colon in one pass, so a second marker remains.

### `S34.6`: Documentation
- **`S34.6a`:**
  - **Given:** `docs/adr/0004-dual-agent-mechanical-enforcement.md`, `docs/enforcement-matrix.md` and `CHANGELOG.md`.
  - **When:** they are read after the change.
  - **Then:** an amendment of the ADR records the two readers and why the stricter decision wins, the purpose in `A5` and the open forms of section 6. It describes only the second design, and names the first one as a rejected alternative. The matrix links to that amendment. The changelog has an entry for `specs/034`.

---

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | The latency check of `tests/test_hooks.sh` still passes, and `S34.4e` limits long commands. The prototype of `A3` needs 0.12 ms for a short command. Of the samples of 200,000 characters that it measured, the slowest (backticks) needs 1.7 s with the first reader and 2.0 s with the second, so it reaches the time limit and asks. |
| **Security** | Decisions get stricter or stay the same, by construction (`S34.4d`). The guard still runs nothing from the command it reads. |
| **Accessibility** | N/A: no user interface. |
| **Privacy/PII** | N/A: the guard stores and sends nothing new. |
| **Availability** | An error in the guard asks the human instead of letting the command pass (`S34.4c`). The human applies the script only after the suites pass in a scratch copy. |
| **Cost** | No model calls and no new dependency. |
| **Compatibility** | Payloads, decisions, reason codes and `AI_WORKFLOW_ENFORCE` do not change. |

---

## 5. Risks, Edge Cases & Failure Modes

- **R1 — More false questions:** text in a heredoc that looks like a gated command is checked after an empty line too. Today it is already checked when there is no empty line. Agents can write such files with the file tool instead.
- **R2 — A heredoc inside double quotes:** in `git commit -m "$(cat <<'EOF' ... EOF)"` the body counts as quoted text. One unpaired `"` in the message leaves the whole command unbalanced, so `S34.2d` applies. Two such messages in one command could hide a command between them.
- **R3 — The guard is live after the merge:** both agents run the file from the `main` checkout. A defect affects every session at once.
- **R4 — A slow command asks:** when the time limit ends the check before the first reader gives `deny`, a command that would be denied gets `ask`. Two readers need about twice the time, so commands of about 150,000 characters may ask. Today the hook timeout ends the guard without any decision.
- **R5 — Raw patterns are slow on one long line:** the present patterns need quadratic time when a tool name is repeated on one line. 40 KB of it already passes the hook timeout today. The time limit of `S34.4e` turns that into a question; the patterns do not change.
- **R6 — Two readers to maintain:** the checks exist once, but the splitting of commands exists twice. A later change to the first reader fails `evidence/check_floor.py`, which belongs to this spec and is not part of the test suites. The comments in the guard say which reader is which and why both stay.
- **R7 — False denials of today stay:** the change cannot remove any of them. The six weaker decisions that the first design accepted, such as `if grep -q -- --yolo f`, are given up.
- **Rollback:** the human runs `git checkout 26a2132b887686624ec23a8ff5f6152c2ad5fc33 -- hooks/pre-tool-guard.py` in `main` and commits. This restores the guard alone, in one step, and keeps `S34.5a`; the new cases of `tests/test_hooks.sh` then fail. `AI_WORKFLOW_ENFORCE=off` in the environment of the agent process turns the guard off in the meantime.

---

## 6. Boundaries & Out of Scope

- **In Scope:** `S34.1`–`S34.6`.
- **What counts as a defect of this change:** a decision that is weaker than on the Baseline Commit, or a form of `S34.1`–`S34.5` that does not get its decision. Another form that gives `allow` both on the Baseline Commit and after the change is an open form: it is added to the ADR and does not stop this spec.
- **Out of Scope:** these forms give `allow` today for some gated commands and stay open. The ADR amendment lists them:
  - A `cd` into a protected directory that is not the last `cd` of the command, or that is reached with `cd ..`, as in `cd hooks/sub`, `cd ..`; and a `cd` in a heredoc body or a child shell, which counts for the commands after it.
  - `stdbuf` or `setsid` before `git push`; `sudo --user <name>`; `xargs --max-args <n>`; `env -iu <name>`; `env -a <name>`; `su -c`; `find -exec`.
  - `env -C <directory>` before a command that names a protected file relative to that directory.
  - A redirection with `>|` or `>&` to a protected path.
  - A quoted operator as an argument, as in `rm ';' <protected path>`, an option after `2>&1`, and a redirection before the command.
  - An unquoted or quoted value with a space in a part of the command that cannot be read, as in a heredoc with an apostrophe before `git -C "/a b" push`.
  - A command inside double quotes in a `$(...)` that contains another `$(...)` or any parentheses, such as a heredoc with a message like `fix(hooks): x`.
  - A command between two `git commit -m "$(cat <<'EOF' ...)"` whose messages have one unpaired `"` each (`R2`).
  - Aliases, variables that hold a command, and scripts written to a file and then run.
- Also out of scope: skipping heredoc bodies that only become a file, and a full shell parser as a dependency.
