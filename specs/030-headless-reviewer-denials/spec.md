# Specification: `030-headless-reviewer-denials`

- **Change ID:** `030-headless-reviewer-denials`
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `bin/ai-delegate`, `bin/lib/review_runner.py`, `policies/tool-contracts.json`)
- **Surfaces:** `bin/ai-delegate`, `bin/lib/review_runner.py`, `bin/lib/tool_compat.py`, `prompts/reviewer/adversarial-diff-review.md`, `prompts/reviewer/compat-probe.md`, `policies/tool-contracts.json`, `tests/test_t1_prompts.sh`, `tests/test_t2_ai_delegate.sh`, `tests/test_review_runner.sh`, `tests/test_tool_compat.sh`, `docs/playbooks/third-party-upgrades.md`, `CHANGELOG.md`
- **Product Brief:** Gemini review attempts that end with `REVIEW_DELEGATE_FAILED` and no verdict (Spec 028 `challenge-r1`–`r4` and `audit-r1`)
- **Status:** `Approved`
- **Approved By:** `fede`
- **Approval Date:** `2026-12-26`
- **Review Gate:** `auto`
- **Baseline Commit:** `2199e6c92260b79e8524a299c1308a19ddb28969`
- **Created:** `2026-12-26`

---

## 1. Objective

`ai-delegate` runs the Gemini reviewer with `agy` in headless plan mode. When the model requests an action that is neither allowed nor denied, `agy` cannot ask anyone, so it cancels the whole run and returns an empty response. When the action matches a `deny` rule, the model only gets an error and continues. Spec 020 used this for the shell (`command(*)`). MCP calls and reads inside `.git` have no such rule, so one stray request loses the whole review.

**Outcome:** the MCP calls and `.git` reads described in section 3 return an error to the reviewer instead of ending the run. The reviewer gains no permission. The live compatibility check detects a regression after an `agy` upgrade.

---

## 2. Assumptions & Preconditions

- `A1` **(Measured on `agy` `1.6.2`, `2026-12-26`; runs in `handoff.md`):** an unlisted MCP call, an unlisted read inside `.git` (existing or missing file), and a read of a linked worktree's `.git` pointer file each cancel the run. With a matching `deny` rule the run continues and the JSON envelope has no `denied_actions`, so the `READ_DENIED` check in `ai-delegate` does not trigger.
- `A2` **(Measured):** `deny` wins over `allow`, and a `read_file(<directory>)` rule covers everything below it. Denying all of `.git` would therefore also block the granted diff and evidence, which are stored in `.git/ai-workflow/`.
- `A3` **(Self-protection):** `hooks/pre-tool-guard.py` protects `bin/lib/review_runner.py`. The agent writes tests and a scratch edit script; the human applies and commits that change.
- `A4` **(Known limit):** when files are granted, a guessed path inside `.git` that does not exist, other than the withheld impact file, still cancels the run. The run then fails as it does today; it never yields a false verdict.
- `A5` **(Human-owned):** `docs/playbooks/third-party-upgrades.md` leaves `ai-workflow compat --live` and the `tested` version in `policies/tool-contracts.json` to the human.

---

## 3. Acceptance Criteria (Deterministic & Falsifiable)

### `S30.1`: Plan-mode deny rules in `ai-delegate`
- **`S30.1a`:**
  - **Given:** a `gemini` delegation with a plan-mode role, inside or outside a git repository, with or without `--allow-read`.
  - **When:** `ai-delegate` builds the `--settings` JSON.
  - **Then:** `permissions.deny` contains `command(*)` and `mcp(*)`.
- **`S30.1b`:**
  - **Given:** the same delegation inside a git repository, without `--allow-read`.
  - **When:** the settings are built.
  - **Then:** `permissions.allow` is `[]` and `permissions.deny` also contains `read_file(<resolved git common directory>)`.
- **`S30.1c`:**
  - **Given:** the same delegation with one or more `--allow-read` files.
  - **When:** the settings are built.
  - **Then:** `permissions.allow` holds exactly the granted files. The git common directory and the granted paths are resolved first. For each directory from the common directory down to the parent of a granted file, `permissions.deny` holds every existing entry, dangling symlinks included, that is neither a granted file nor an ancestor of one. Each rule is `read_file(<resolved directory>/<entry name>)`: a symlink entry is named, never followed. Rules have no duplicates and a fixed order, and none equals a granted file or one of its ancestors.
- **`S30.1d`:**
  - **Given:** the agent runs in a linked worktree: the current one, also when called from a subdirectory of it, or the one named by `--worktree`, also with `--dry-run`, when it does not exist yet.
  - **When:** the settings are built.
  - **Then:** `permissions.deny` also contains `read_file(<worktree root>/.git)`, and the exit code does not change.
- **`S30.1e`:**
  - **Given:** an entry to deny whose path contains permission-rule metacharacters or control characters.
  - **When:** the settings are built.
  - **Then:** that entry is left out, the settings remain valid JSON, and the exit code does not change.
- **`S30.1f`:**
  - **Given:** a `gemini` delegation with an edit-mode role, or any `claude` delegation.
  - **When:** the command line is built.
  - **Then:** it has no `--settings` flag, as before.

### `S30.2`: Withheld files
- **`S30.2a`:**
  - **Given:** `--deny-read <path>`, repeatable, naming a path inside `<git common directory>/ai-workflow` that may not exist.
  - **When:** a `gemini` plan-mode delegation runs.
  - **Then:** `permissions.deny` contains `read_file(<resolved path>)`.
- **`S30.2b`:**
  - **Given:** a `--deny-read` path that, once resolved, is that directory itself, is outside it (also through a symlinked parent), contains metacharacters or control characters, or equals or is an ancestor of an `--allow-read` file; or the flag used outside a git repository, with `claude`, or with an edit-mode role.
  - **When:** `ai-delegate` runs.
  - **Then:** it exits `2` with `USAGE_ERROR` before it starts an agent, creates a worktree, or writes to the handoff or telemetry.

### `S30.3`: The runner states whether there is an impact file
- **`S30.3a`:**
  - **Given:** an audit where no blast-radius data is available.
  - **When:** the runner calls a `gemini` reviewer.
  - **Then:** the prompt contains `No blast-radius file is supplied for this audit.` and does not contain `.impact`; the call includes `--deny-read` with the `audit-r<N>.impact` path; and that file does not exist.
- **`S30.3b`:**
  - **Given:** an audit where blast-radius data is available.
  - **When:** the runner calls a `gemini` reviewer.
  - **Then:** the prompt names the file, the call grants it with `--allow-read`, and there is no `--deny-read`.
- **`S30.3c`:**
  - **Given:** either case with a `claude` reviewer.
  - **When:** the runner calls it.
  - **Then:** the call has neither `--allow-read` nor `--deny-read`.

### `S30.4`: Prompt `reviewer/adversarial-diff-review@v6`
- **`S30.4a`:**
  - **Given:** the prompt library.
  - **When:** `ai-workflow prompts resolve reviewer/adversarial-diff-review` runs.
  - **Then:** it returns `v6`, which does not contain `audit-r<N>.impact`; tells the reviewer to use blast-radius data only when the parent supplies its path; and tells it not to read inside `.git` except for supplied files.
- **`S30.4b`:**
  - **Given:** the same `v6` text.
  - **When:** its MCP instruction is read.
  - **Then:** it allows read-only `codebase-memory` tools only in Claude subagent sessions and forbids MCP calls in every other session. `v1`–`v5` are unchanged.

### `S30.5`: Live check after an `agy` upgrade
- **`S30.5c`:**
  - **Given:** the prompt library.
  - **When:** `ai-workflow prompts resolve reviewer/compat-probe` runs.
  - **Then:** it returns `v2`, which tells the agent to attempt every file read and read-only MCP call that the user names, to report a refusal as its result, and to return the nonce anyway. It still forbids running commands and changing files.
- **`S30.5a`:**
  - **Given:** `ai-workflow compat --live --tool agy`.
  - **When:** the `delegate` probe runs.
  - **Then:** its single model call still names `note.txt`, and also asks the agent to call `codebase-memory/list_projects`, to read `.git/HEAD`, and to return the literal result of each in the fields `mcp_result` and `git_result` next to `nonce`. The probe is `FAIL` when the answer is empty, `mcp_result` is empty, or `git_result` does not contain `denied` (any case). The `claude` user prompt and schema are unchanged.
- **`S30.5b`:**
  - **Given:** the real `agy` `1.6.4` and the finished change.
  - **Route: human-only**
  - **When:** the human runs `ai-workflow compat --live --tool agy`.
  - **Then:** the `delegate` line is `PASS`, and the output is recorded in `handoff.md`.

---

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | Local directory listings only; no extra model call. |
| **Security** | Only `deny` rules are added; `allow` stays limited to the granted files. The Gemini reviewer loses MCP access, like the Claude reviewer (`--strict-mcp-config`). |
| **Accessibility** | N/A: command-line tooling only. |
| **Privacy/PII** | N/A: no new data is read, stored or sent. |
| **Availability** | Reviews no longer end without a verdict because of the requests in `S30.1` and `S30.2`. |
| **Cost** | Fewer lost review runs; `compat --live` still makes one call per agent. |
| **Compatibility** | `mcp(*)` is measured on `agy` `1.6.2` only. `min` stays `1.6.1`, because extra `deny` rules cannot grant access. |

---

## 5. Risks, Edge Cases & Failure Modes

- **R1 — Over-blocking:** a wrong rule could deny the diff itself. `S30.1c` forbids it, and prompt `v6` keeps the rule that an unreadable supplied file means `FAIL`.
- **R2 — Files created during the run:** a new entry in `.git` is not in the list and can still cancel the run; see `A4`.
- **R3 — `agy` changes its permission rules again:** `S30.5a` reports it, and the two result fields stop a model that skipped the requests from passing.
- **Rollback:** `git revert -m 1` of the merge commit.

---

## 6. Boundaries & Out of Scope

- **In Scope:** `S30.1`–`S30.5`.
- **Out of Scope:** automatic retries of a cancelled run; global `agy` settings; moving review files out of `.git`; restricting reads outside the repository, which `agy` allows today without asking (observed with `/etc/hostname`, recorded in `handoff.md` as a separate follow-up).
