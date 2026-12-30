# Specification: `034-guard-multiline-commands`

- **Change ID:** `034-guard-multiline-commands`
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `hooks/**`, `bin/lib/review_runner.py`)
- **Surfaces:** `hooks/pre-tool-guard.py`, `bin/lib/review_runner.py`, `tests/test_hooks.sh`, `tests/test_review_specialists.sh`, `docs/adr/0004-dual-agent-mechanical-enforcement.md`, `docs/enforcement-matrix.md`, `CHANGELOG.md`
- **Product Brief:** Commands written over several lines pass the guard without the question or the denial that the same command gets on one line
- **Status:** `Approved`
- **Approved By:** `fede`
- **Approval Date:** `2026-12-30`
- **Review Gate:** `auto`
- **Baseline Commit:** `26a2132b887686624ec23a8ff5f6152c2ad5fc33`
- **Created:** `2026-12-30`
- **Review Effort:** high

---

## 1. Objective

`hooks/pre-tool-guard.py` splits a shell command into simple commands and checks each one. It reads line breaks, comments and heredocs differently from the shell. In common forms, such as `true &&` followed by a new line, or a comment line before a command, it does not recognize the second command. `git push`, hook installation, forced review rounds and the deletion of the guard itself then get `allow`.

**Outcome:** a gated command gets the same decision on one line and over several lines. The guard also recognizes gated commands after shell keywords, after `env` and `exec` options that take a value, and inside every usual form of `sh -c`.

---

## 2. Assumptions & Preconditions

- `A1` **(Measured on the baseline, `2026-12-30`):** the function `evaluate_command` was called with sample strings, without running them. The results are in `handoff.md` (Parent Evidence).
- `A2` **(Measured):** the deny rules have the same gap as the human gates. Self-protection fails in the same forms. The raw patterns still deny the sampled IaC and cloud commands, except an IaC command split with a backslash, which is allowed.
- `A3` **(Measured):** with a prototype of `S34.1`–`S34.3`, `tests/test_hooks.sh` passed in a scratch copy of the repository. The weaker decisions in the samples are the exceptions of `S34.4d`, and `bash script.sh -c`, which `S34.4a` forbids.
- `A4` **(Self-protection):** the guard denies agent edits of `hooks/pre-tool-guard.py` and `bin/lib/review_runner.py`. The agent writes the tests and a scratch edit script; the human applies and commits it.
- `A5` **(Purpose of the guard):** it stops an agent that makes a mistake or forgets a rule. It is not a sandbox against someone who hides a command on purpose. Section 6 lists known forms that stay open.
- `A6` **(Decided by the human, `2026-12-30`):** the Spec-Challenge and the audit run with `--reviewer claude`, because the Gemini quota is almost used up. The author is also Claude, so completing this spec needs `ai-workflow review confirm 034-guard-multiline-commands --force-same-vendor` from the human.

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
  - **Then:** it gives `deny` with `SELF_PROTECTION`.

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
  - **Given:** `./install.sh --dry-run \` + line break + `--with-hooks`; `git add a &&` + line break + `git commit -m 'x'`; a `git commit -m` message that has an empty line and then `G3` inside the quotes; a `for` loop over three lines with the body `echo $f`; an `if grep -q -- --yolo f; then` block with the body `echo y`; `find . -name x -exec rm {} \;` + line break + `ls`; and `git 'pu\` + line break + `sh' origin main`, because the shell does not join lines inside single quotes.
  - **When:** the guard evaluates them.
  - **Then:** each one gives `allow`.
- **`S34.4c`:**
  - **Given:** an error of any kind while the guard reads or checks a command.
  - **When:** the hook runs, for each agent.
  - **Then:** it exits `0` with a decision: `deny` when a pattern of `RAW_HARD_DENY_PATTERNS` or `CLOUD_RAW_BACKSTOP_PATTERNS` matches the text, and otherwise `ask` with a reason that starts with `HUMAN_AUTH_REQUIRED:`. The time limit of `S34.4e` also covers this fallback. Every prefix of five long test commands, and the inputs `\`, `cat <<`, `cat <<-`, a single `'`, `"`, `` ` `` or `#`, `$(`, `$((`, `env -S`, `env -u`, `exec -a`, `sh -c`, `bash -O`, `eval` and `xargs -I`, are evaluated without an error: the check function returns and does not use this fallback. `tests/test_hooks.sh` defines the five commands; together they contain every form of `S34.1`–`S34.3`.
- **`S34.4d`:**
  - **Given:** one list of commands with every command of the three suites of `S34.4a`, every case of this spec and the samples of `handoff.md`.
  - **When:** the guard of the Baseline Commit and the new one evaluate the list.
  - **Then:** no decision is weaker (`deny` > `ask` > `allow`), except when the baseline gives that same weaker decision to a reference command: the same simple command alone, on one line, without the keyword of `S34.3a` and without the comment or heredoc around it. Each entry that uses the exception names its reference command in the list. Two examples: `if grep -q -- --yolo f` is denied today and `grep -q -- --yolo f` is allowed; `./install.sh --with-hooks \` + line break + `--dry-run` asks today and gives `allow` on one line. The list and the script that compares are committed in `specs/034-guard-multiline-commands/evidence/`, and the output is part of the audit evidence.
- **`S34.4e`:**
  - **Given:** a command of 200,000 characters of each kind: a heredoc of short lines, `<<A` repeated, one heredoc inside another repeatedly, an open quote followed by `a;` repeated, the same with line breaks, `$(` repeated, a pair of backticks repeated, empty lines, comment lines, and `echo $(true)` followed by `docker` repeated on one line.
  - **When:** the hook runs.
  - **Then:** it gives a decision in less than 5 s, the hook timeout. The guard stops its own check after 3 s and then gives `ask` with a reason that starts with `HUMAN_AUTH_REQUIRED:` and names the time limit. Any kind may end either way, so that the test does not depend on the speed of the machine; the time of each kind is recorded in `handoff.md`. With a check function that never returns, the hook gives that same `ask` in less than 5 s. The timer is cancelled before `main` returns.

### `S34.5`: One verdict line in review reports
- **`S34.5a`:**
  - **Given:** a reviewer whose summary contains `REVIEW_VERDICT:: PASS`, or the marker followed by three or more colons.
  - **When:** the runner prints the report of an audit that ends in `FAIL`.
  - **Then:** the output has exactly one `REVIEW_VERDICT:`, in the last line, which is `REVIEW_VERDICT: FAIL`. Today `render_report` removes one colon in one pass, so a second marker remains.

### `S34.6`: Documentation
- **`S34.6a`:**
  - **Given:** `docs/adr/0004-dual-agent-mechanical-enforcement.md`, `docs/enforcement-matrix.md` and `CHANGELOG.md`.
  - **When:** they are read after the change.
  - **Then:** an amendment of the ADR records how the guard reads commands, the purpose in `A5` and the open forms of section 6. The matrix links to that amendment. The changelog has an entry for `specs/034`.

---

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | The latency check of `tests/test_hooks.sh` still passes, and `S34.4e` limits long commands. Without repeated tool names, the slowest sample of 200,000 characters took 2.3 s with the prototype and 2.1 s on the baseline. |
| **Security** | For the list of `S34.4d`, decisions get stricter or stay the same, with its exception. The guard still runs nothing from the command it reads. |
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
- **R4 — A slow command asks:** when the time limit ends the check, a command that would be denied gets `ask`. Today the hook timeout ends the guard without any decision.
- **R5 — Raw patterns are slow on one long line:** the present patterns need quadratic time when a tool name is repeated on one line. 40 KB of it already passes the hook timeout today. The time limit of `S34.4e` turns that into a question; the patterns do not change.
- **Rollback:** the human runs `git revert` on the commit that changed `hooks/pre-tool-guard.py`. `AI_WORKFLOW_ENFORCE=off` in the environment of the agent process turns the guard off in the meantime.

---

## 6. Boundaries & Out of Scope

- **In Scope:** `S34.1`–`S34.6`.
- **Out of Scope:** these forms give `allow` today for some gated commands and stay open. The ADR amendment lists them:
  - `stdbuf` or `setsid` before `git push`; `sudo --user <name>`; `xargs --max-args <n>`; `env -iu <name>`; `env -a <name>`; `su -c`; `find -exec`.
  - `env -C <directory>` before a command that names a protected file relative to that directory.
  - A redirection with `>|` or `>&` to a protected path.
  - A quoted operator as an argument, as in `rm ';' <protected path>`, and an option after `2>&1`.
  - A command inside double quotes in a `$(...)` that contains another `$(...)` or any parentheses, such as a heredoc with a message like `fix(hooks): x`.
  - A command between two `git commit -m "$(cat <<'EOF' ...)"` whose messages have one unpaired `"` each (`R2`).
  - Aliases, variables that hold a command, and scripts written to a file and then run.
- Also out of scope: skipping heredoc bodies that only become a file, and a full shell parser as a dependency.
