# ADR 0004: Dual-Agent Mechanical Enforcement Architecture (Hooks, Pre-Commit & CI)

- **Date:** `2026-11-27`
- **Status:** `Accepted` (by `fede`, `2026-11-27`)
- **Related IDs:** `A-04`, `P-08`, `D-03`, `D-04`
- **Related Specs:** `specs/003-mechanical-enforcement-and-hooks/spec.md`

---

## Context

In `ai-workflow` v2.5, critical invariants live only as prose in `GLOBAL_RULES.md`:
- No `--yolo` or `--dangerously-skip-permissions`.
- No `git push` or production deploy without human authorization.
- No Tier 2/3 implementation without `specs/<change>/spec.md` containing `Status: Approved`.
- Slices `<= 400` authored changed lines, Conventional Commits, no `Co-Authored-By`, no committed secrets.

Prose rules can be overlooked by any LLM under context pressure. Baseline verification (`00-baseline.md`) confirmed that **both** agents natively support lifecycle hooks:
- **Claude Code:** `~/.claude/settings.json` (`PreToolUse`, `PostToolUse`, `Stop`, etc.).
- **Antigravity:** `~/.gemini/config/hooks.json` and workspace `.agents/hooks.json` (`PreToolUse`, `PostToolUse`, `SessionStart`, `PreInvocation`, `PostInvocation`, `Stop` — verified in `agy-customizations/docs/hooks.md`).

## Decision

Implement a **4-layer defense-in-depth enforcement stack** backed by **shared, agent-agnostic scripts** in `~/.config/ai-workflow/hooks/`:

1. **Layer 1 — Shared Agent `PreToolUse` Guards (`hooks/pre-tool-guard.py`):**
   - Invoked by thin adapters in both Claude Code (`settings.json` `PreToolUse`, exit `0` + `hookSpecificOutput.permissionDecision: "deny"|"ask"|"allow"`) and Antigravity (`~/.gemini/config/hooks.json` as an isolated named set `"ai-workflow-guard"` with matcher `"*"`, exit `0` + `{"decision": "deny"|"ask"|"allow", "reason": "..."}` per `agy-customizations/docs/hooks.md:183-219`, preserving existing sets like `"orca-status"`).
   - Blocks forbidden flags (`--yolo`, `--dangerously-skip-permissions`), `tofu apply|destroy` / `terraform apply|destroy`, `gentle-ai review mode enable|disable`, and self-tampering edits to hook/guard files (via file tools or Bash `sed -i`); returns `"ask"` for `git push`; warns/blocks edits to `High-Risk Surfaces` when no matching `Status: Approved` spec is active.
   - Supports configurable mode via `AI_WORKFLOW_ENFORCE=off|warn|block` (environment-only; inline command prefixes like `AI_WORKFLOW_ENFORCE=off tofu apply` are still denied). **Decision recorded (OQ-5, `fede`, 2026-11-27):** hard safety rules block immediately; spec and diff-size gates warn for 1 week / pilot, then block.
2. **Layer 2 — Git Hooks (`lefthook` opt-in template + standalone `hooks/commit-guard.sh`):**
   - `commit-msg`: Conventional Commits (exempting merge/revert/`fixup!`) + reject `Co-Authored-By` AI trailers.
   - `pre-commit`: staged diff authored-line guard (`<= 400` lines excluding lockfiles/generated files). *(Secret scanning & SAST are delivered separately in `specs/006`.)*
3. **Layer 3 — CI Gate Template (server-side in target repos with CI):**
   - Provides reusable CI verification (`hooks/ci-spec-gate.py`) requiring Tier 2/3 PRs touching `High-Risk Surfaces` to reference a matching `Status: Approved` spec. *(Note: `~/.config/ai-workflow` itself has no `.github/` CI yet; Layer 3 is shipped as a template for target repos.)*
4. **Layer 4 — Minimal Prose Contract (`GLOBAL_RULES.md`):**
   - Only rules that cannot be mechanically checked remain as concise prose; `+0` bytes hard cap on global rules.

## Alternatives Considered

- **Claude-only hooks + prose-only Antigravity:** Unnecessary now that Antigravity's native `hooks.json` `PreToolUse` is confirmed.
- **Python `pre-commit` framework vs `lefthook`:** `lefthook` is a single fast Go binary with native parallel execution and zero Python venv overhead per repo; `pre-commit` remains a documented fallback for Python-only repos.

## Consequences

- **Positive:** Eliminates reliance on LLM compliance for hard safety boundaries across **both** agents; enables trimming redundant prose from `GLOBAL_RULES.md`.
- **Negative / Tradeoffs:** Hook scripts must be fast (`< 150ms`), strictly fail-safe (hard safety rules fail-closed on raw command text even on malformed JSON; spec/size gates fail-open with stderr warning), and thoroughly tested in `tests/` for both Claude Code and Antigravity payload schemas (exact Antigravity `PreToolUse` stdin JSON schema verified in `003:T1`).

## Amendment (`2026-12-09` — `specs/018-v3.2-release-and-coauthor-policy`)

- **Change:** Removed the AI `Co-Authored-By` trailer rejection from `hooks/commit-guard.sh` (`commit-msg`) and the corresponding prose clauses in `GLOBAL_RULES.md`, `rules/*`, `templates/AGENTS.md`, `sdlc-tdd-builder/SKILL.md`, and `docs/enforcement-matrix.md`.
- **Retained:** `commit-guard.sh` continues to enforce Conventional Commits (with `Merge`, `Revert`, `fixup!`, and `squash!` exemptions) and the `<= 400` authored changed lines `pre-commit` cap.

## Amendment (`2026-12-30` — `specs/034-guard-multiline-commands`)

- **Problem:** the guard read line breaks, comments and heredocs differently from the shell. Gated commands after `&&` and a line break, after a comment line or after a heredoc with an apostrophe got `allow`, also `git push` and the deletion of the guard.
- **Purpose of the guard:** it stops an agent that makes a mistake or forgets a rule. It is not a sandbox against someone who hides a command on purpose.
- **Decision:** the guard reads each command twice and gives the stricter decision (`deny` > `ask` > `allow`). Both readers live in `hooks/pre-tool-guard.py` and use the same checks (`check_commands`).
  1. **The first reader** (`split_shell_segments_checked`) is the one from before this change, and so are the checks. Neither changed. It is the floor: a defect in the second reader can only add a question or a denial. The one weaker result that remains possible is the question after the time limit.
  2. **The second reader** (`read_lines`) reads lines as the shell does. The two readers must not be merged.
- **How the second reader works:**
  1. `logical_lines` reads the text once, character by character. It joins lines that end in a backslash, leaves out comments, and separates heredoc bodies. A quote in a body does not affect the text after it. A `<<` inside `((...))` starts no heredoc.
  2. Each line is split into simple commands at every unquoted run of `;`, `|`, `&`, `(` and `)`. Heredoc bodies, `$(...)`, the text of `sh -c` and the value of `env -S` are read in the same way, and a body is checked in the place of its line. Below six levels of nesting the text is only split into pieces, and none of it is left out.
  3. `unwrap_words` skips shell keywords and wrappers (`env`, `sudo`, `timeout` and similar, also with a path) to find the program.
  4. When a quote is not closed, each piece of the unreadable part is checked, and the words after `sh -c` in it.
  5. A redirection to a protected path on a `cd` command is denied, because the checks skip `cd`.
- **Errors and time:** after an error in one reader, the guard denies if a raw pattern matches or the other reader denies, and asks the human otherwise. After 3 s it asks the human, because the hook timeout of 5 s would end it without a decision. A denial of the first reader ends the check, so the second one cannot change it.
- **Forms that stay open** (`allow` for some gated commands):
  - `stdbuf` or `setsid` before `git push`; `sudo --user <name>`; `xargs --max-args <n>`; `su -c`; `find -exec`.
  - Grouped or rare options: `env -iu <name>`, `env -iS`, `env -iC`, `env -a <name>`, `exec -ca <name>`.
  - `env -C <directory>` before a command that names a protected file relative to that directory.
  - A `cd` into a protected directory that is not the last `cd` of the command, or that is reached with `cd ..`; and a `cd` in a heredoc body or a child shell, which counts for the commands after it. A redirection on a `cd` command is compared as it is written, as in `cd hooks; cd . > pre-tool-guard.py`.
  - A redirection with `>|` or `>&` to a protected path, a quoted operator as an argument (`rm ';' <protected path>`), an option after `2>&1`, and a redirection before the command (`2>&1 git push`).
  - A value with a space in a part of the command that cannot be read, as in `git -C "/a b" push` on the line of an open quote.
  - `bash` that finds a gated program by its name as a script, as in `bash <<EOF git push`.
  - A `#` after a space in quotes that are nested in `"$(...)"`, as in `echo "$(echo "a # b")"; <command>`.
  - A command inside double quotes in a `$(...)` that contains another `$(...)` or any parentheses, such as a heredoc with a message like `fix(hooks): x`.
  - A command between two `git commit -m "$(cat <<'EOF' ...)"` whose messages have one unpaired `"` each.
  - A command in `{ ...; }` on a line that `shlex` rejects, as in `echo $'don\'t'; { <command>; }` before a line with one unpaired `'`.
  - A command string in ANSI-C quotes, as in `bash -c $'<command>'`.
  - Aliases, variables that hold a command, and scripts written to a file and then run.
- **Alternatives rejected:** a new reader in place of the first one, which was the first design of `specs/034`: four audits each found commands that it let through and the old one stopped, and tests cannot prove that there are no others; a full shell parser, because the guard would need a dependency; and more raw patterns over the whole text, because they also match quoted text and are slow on long lines.
- **Tradeoff:** text in a heredoc that looks like a gated command is checked, also after an empty line. Agents write such files with the file tool instead. The splitting of commands exists twice, and a short command needs about 0.1 ms more. Commands of 200,000 characters may reach the time limit and ask. The false denials of the first reader stay, such as the one for `if grep -q -- --yolo f`.
