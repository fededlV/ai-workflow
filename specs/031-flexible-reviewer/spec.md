# Specification: `031-flexible-reviewer`

- **Change ID:** `031-flexible-reviewer`
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `GLOBAL_RULES.md`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `bin/ai-delegate`, `bin/ai-workflow`, `bin/lib/review_runner.py`, `bin/lib/review_gate.py`, `policies/**`)
- **Surfaces:** `bin/ai-delegate`, `bin/ai-workflow`, `bin/lib/quota.py`, `bin/lib/review_runner.py`, `bin/lib/review_gate.py`, `bin/lib/spec_tools.py`, `bin/lib/telemetry.py`, `bin/lib/metrics.py`, `policies/model-routing.json`, `policies/tool-contracts.json`, `prompts/architect/spec-challenge.md`, `tests/**`, `GLOBAL_RULES.md`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `plugins/sdlc-studio/skills/**`, `templates/GLOSSARY.md`, `templates/GEMINI.md`, `docs/adr/0013-flexible-reviewer.md`, `docs/enforcement-matrix.md`, `GLOSSARY.md`, `README.md`, `CHANGELOG.md`
- **Product Brief:** Reviews on Gemini Carbon high use up the Gemini quota, and the workflow stops until it resets
- **Status:** `Approved`
- **Approved By:** `fede`
- **Approval Date:** `2026-12-29`
- **Review Gate:** `auto`
- **Baseline Commit:** `2ab5d00c6789be8a7d92607f7f8cbd92f0eda9d2`
- **Created:** `2026-12-29`

---

## 1. Objective

A spec written by Claude can only be challenged and audited by Gemini, and a spec written in Antigravity only by Claude. `ai-workflow review --reviewer claude` already runs for any author, but the `Stop` gate and `ai-workflow spec phase` reject a receipt from the author's own vendor. When one quota runs out, work stops. Every Tier 2 and Tier 3 review also uses the most expensive model, and telemetry does not record tokens, so the cost cannot be compared.

**Outcome:** the user chooses the reviewer or leaves it on `auto`, which prefers the other vendor and switches when that vendor has no quota. Challenges and Tier 2 audits use cheaper models; Tier 3 audits stay on the strongest ones. Each delegated run records its tokens. A Tier 3 change audited by its author's own vendor closes only after a human confirms it.

---

## 2. Assumptions & Preconditions

- `A1` **(Measured on `agy` `1.6.5`, `2026-12-29`):** `agy usage --json` takes about 5 s, reports `0` tokens, and returns `command.data.groups[].buckets[]` with `id`, `remaining_fraction` and an optional `reset_time`. The subcommand exists since `agy` `1.5.22` (its changelog), below our `min` `1.6.1`. The Gemini buckets are `gemini-weekly` and `gemini-5h`; the buckets of the Claude and GPT models that `agy` offers are separate (`3p-weekly`, `3p-5h`).
- `A2` **(Measured on `agy` `1.6.5` with the 5-hour limit used up):** a run exits `3` with `status` `ERROR`, zero tokens, and `error` `Individual quota reached. Please upgrade your subscription to increase your limits. Resets in 2h4m41s.`
- `A3` **(Observed in 7 local Claude Code transcript records):** a used-up limit is an API error with status `429` and the text `You've hit your 5-hour limit · resets <time>`. `claude --help` (`2.1.358`) lists no command that reports the remaining quota.
- `A4`: the `claude -p` envelope has `is_error`, `api_error_status` and `result` (measured on a successful run of `2.1.358`). Their values for a used-up limit are not measured, so `S31.2b` accepts either the status or the text.
- `A5` **(Measured on both CLIs):** the `agy` envelope has `usage` with `input_tokens`, `output_tokens`, `thinking_tokens` and `cache_read_tokens`. The `claude` envelope has `usage` with `input_tokens`, `output_tokens`, `cache_read_input_tokens`, `cache_creation_input_tokens` and `output_tokens_details.thinking_tokens`. The vendors may count differently, so totals are never added across vendors.
- `A6` **(Self-protection):** `hooks/pre-tool-guard.py` protects `bin/lib/review_runner.py`, `bin/lib/review_gate.py` and what the gate imports. The agent writes tests and a scratch edit script; the human applies and commits it. The quota check runs as a subprocess and is never imported by those files.
- `A7` **(Measured):** `pre-tool-guard.py` already answers `ask` for any `ai-workflow review` command with an argument that starts with `--force`, so `S31.5` needs no hook change.
- `A8`: a same-vendor Tier 3 audit needs human confirmation (decided by the human, `2026-12-29`). A same-vendor challenge does not, because the human approves the spec afterwards, and neither does a same-vendor Tier 2 audit, in line with `GLOBAL_RULES.md` (both proposed; the human decides them with the approval).
- `A9` **(Proposed; the human decides it with the approval):** Tier 3 audits stay on `gemini-4-carbon-high` and `opus` `high` until Spec 032 defines when to escalate.

---

## 3. Acceptance Criteria (Deterministic & Falsifiable)

"Own vendor" is the vendor of `Author Agent` (`claude` for `claude`, `gemini` for `antigravity`); "other vendor" is the remaining one.

### `S31.1`: Models by kind of review
- **`S31.1a`:**
  - **Given:** `policies/model-routing.json` with an optional `prompt_routes` object (prompt ID, then tier, then agent, each with `model` and `effort`) that has entries for `architect/spec-challenge`.
  - **When:** `ai-delegate` runs that prompt with `--tier 2` or `--tier 3` and no `--model`.
  - **Then:** it selects `gemini-4-neon-high` without `--effort` for `gemini`, and `sonnet` with `--effort high` for `claude`.
- **`S31.1b`:**
  - **Given:** `reviewer/adversarial-diff-review`, which has no `prompt_routes` entry.
  - **When:** it runs with `--tier 2`, and then with `--tier 3`.
  - **Then:** Tier 2 selects `gemini-4-carbon-medium` or `opus` `medium`; Tier 3 selects `gemini-4-carbon-high` or `opus` `high`. An explicit `--model` or `--effort` still overrides either, as before. The same `routes` apply to any tier or agent that a `prompt_routes` entry leaves out, for example `architect/spec-challenge` with `--tier 1`.
- **`S31.1c`:**
  - **Given:** a `prompt_routes` entry with a prompt ID that has no `prompts/<id>.md`, an unknown tier or agent, an empty mapping, a model that is retired or not in `known_models`, or an effort that is invalid for its agent.
  - **When:** `tests/validate_schemas.py --policies` checks that policy directory.
  - **Then:** it exits `1` and names the entry. A policy without `prompt_routes`, or with entries that leave out tiers or agents, stays valid.

### `S31.2`: `ai-delegate` reports a used-up quota
- **`S31.2a`:**
  - **Given:** `agy` returns a non-`SUCCESS` envelope whose `error` contains `quota reached` or `RESOURCE_EXHAUSTED` (any case).
  - **When:** a delegation ends, with or without `--json-schema`, in plan or edit mode.
  - **Then:** `ai-delegate` exits `6`, prints one stderr line that starts with `DELEGATE_QUOTA_EXHAUSTED: agent=gemini` and includes the reported error, and prints nothing on stdout.
- **`S31.2b`:**
  - **Given:** `claude` returns `is_error: true` with `api_error_status` `429`, or with a `result` that contains `hit your` followed by `limit` on the same line (any case).
  - **When:** the delegation ends.
  - **Then:** the result is the same as in `S31.2a`, with `agent=claude` and the `result` text as the error, or `status 429` when that text is empty.
- **`S31.2c`:**
  - **Given:** any other failure, or a successful answer whose text mentions a quota or a limit.
  - **When:** the delegation ends.
  - **Then:** the exit code and output are the same as before this change.

### `S31.3`: Quota check without tokens
- **`S31.3a`:**
  - **Given:** `bin/lib/quota.py gemini`, which runs `agy usage --json`.
  - **When:** the lowest `remaining_fraction` of the `gemini-*` buckets is below `0.05`, and then when it is `0.05` or more.
  - **Then:** it exits `0` and prints one JSON object with `agent`, `state` (`exhausted`, then `available`), `remaining_fraction`, and the `reset_time` of that bucket or `null`. Other buckets do not count.
- **`S31.3b`:**
  - **Given:** `agy` is missing, exits non-zero, takes more than 15 s, or returns output without a valid `gemini-*` bucket; or the agent is `claude`.
  - **When:** the check runs.
  - **Then:** it exits `0` with `state` `unknown`, and starts no model call.

### `S31.4`: Choosing and switching the reviewer
- **`S31.4a`:**
  - **Given:** `ai-workflow review challenge|audit` with `--reviewer auto`, with `AI_WORKFLOW_REVIEWER=auto`, or with neither set.
  - **When:** the reviewer is resolved.
  - **Then:** the other vendor is preferred and the own vendor is the alternative. Without an `Author Agent`, `AI_WORKFLOW_HOST_AGENT` takes its place, and without both `gemini` is preferred. The flag still wins over the environment, and invalid values still exit `2`.
- **`S31.4b`:**
  - **Given:** `auto`, and a quota check that reports the preferred reviewer as `exhausted`.
  - **When:** the review runs.
  - **Then:** the preferred reviewer is not called, the alternative is, and stderr has one line that starts with `REVIEW_REVIEWER_SWITCHED:` and names both reviewers, the reason, and the reset time when known. With `unknown` or `available` the preferred reviewer is called. The check runs at most once per command, only when `gemini` is the next reviewer to call, and only after every other check of the runner has passed (round limit, diff, lint, secrets and `--run-verify`).
- **`S31.4c`:**
  - **Given:** `auto`, and a call that ends with `ai-delegate` exit `6`.
  - **When:** the alternative has not been tried in this command, and its own quota check, if it is `gemini`, does not report `exhausted`.
  - **Then:** the runner calls it once, with the same attempt number and content, and prints the line of `S31.4b`. Any other failure does not switch.
- **`S31.4d`:**
  - **Given:** `auto` with no reviewer left to try, or an explicit `gemini`, `agy` or `claude` whose call exits `6`.
  - **When:** the command ends.
  - **Then:** it exits `7` with `REVIEW_QUOTA_EXHAUSTED:` naming each reviewer without quota. No receipt is written, the count of failed rounds does not change, and the `Stop` gate pauses as after any attempt without a verdict. An explicit reviewer is never replaced and gets no quota check.
- **`S31.4e`:**
  - **Given:** a review that switched after a failed call, so `handoff.md` has two Prompt Versions rows with the same attempt ID.
  - **When:** the verdict is recorded.
  - **Then:** it is written to the row of the reviewer that gave it, the other row stays without a verdict, and the receipt names that reviewer.

### `S31.5`: Reviews by the author's own vendor
- **`S31.5a`:**
  - **Given:** a current `READY` challenge receipt from either vendor.
  - **When:** `ai-workflow spec phase <slug> Build` runs and the other preconditions hold.
  - **Then:** it moves the phase. With an own-vendor receipt it also prints `NOTE: same-vendor challenge` on stderr. Only Tier 3 needs the receipt, as before.
- **`S31.5b`:**
  - **Given:** a current `PASS` audit receipt from the own vendor.
  - **When:** `ai-workflow spec phase <slug> Complete` runs.
  - **Then:** a Tier 2 spec moves to `Complete` and prints `NOTE: same-vendor audit` on stderr. A Tier 3 spec exits `1` with one `PHASE_REFUSED:` line that names the command of `S31.5c`, unless that receipt was confirmed; then it moves and prints the same note.
- **`S31.5c`:**
  - **Given:** a Tier 3 spec with a current own-vendor `PASS` audit receipt.
  - **When:** `ai-workflow review confirm <slug> --force-same-vendor` runs.
  - **Then:** it exits `0` and adds `same_vendor_confirmed` with the UTC time to the receipt and keeps every other field. Without the flag, for a spec that is not Tier 3 or has no valid `Author Agent`, or with a receipt that is missing, stale, not `PASS`, or from the other vendor, it exits `2` and changes nothing. A new audit removes the confirmation.
- **`S31.5d`:**
  - **Given:** the command of `S31.5c` issued by an agent in Claude Code or Antigravity.
  - **When:** `hooks/pre-tool-guard.py` evaluates it.
  - **Then:** the decision is `ask` with `HUMAN_AUTH_REQUIRED`.
- **`S31.5e`:**
  - **Given:** receipts written before this change.
  - **When:** the runner, the gate or `spec phase` reads them.
  - **Then:** they stay valid. A receipt whose `same_vendor_confirmed` is not a non-empty string is corrupt.

### `S31.6`: `Stop` gate
- **`S31.6a`:**
  - **Given:** a spec that needs a challenge or an audit, or fixes after a review that did not pass.
  - **When:** the gate asks for it.
  - **Then:** the command or flag it names is `--reviewer auto`, and its text does not name a vendor for the review.
- **`S31.6b`:**
  - **Given:** a current passing receipt from either vendor.
  - **When:** the gate runs.
  - **Then:** it does not ask for another review. For an unconfirmed own-vendor Tier 3 audit in `Verify` or `Complete`, it prints one warning that the human must confirm it, does not block the turn, and does not save the closure to Engram until it is confirmed.
- **`S31.6c`:**
  - **Given:** a current `NOT_READY` or `FAIL` receipt from either vendor.
  - **When:** the gate runs.
  - **Then:** it asks only the session that owns the spec, and asks for fixes instead of a new review of the same content. An invalid `Author Agent` still skips the spec with one warning.

### `S31.7`: Token use per run
- **`S31.7a`:**
  - **Given:** a delegated run whose envelope has `usage`.
  - **When:** telemetry is written.
  - **Then:** the record also has `effort`, `input_tokens`, `output_tokens`, `cache_read_tokens`, `cache_write_tokens` and `thinking_tokens`, as reported by the CLI. For `claude`, `cache_read_tokens` is `cache_read_input_tokens`, `cache_write_tokens` is `cache_creation_input_tokens`, and `thinking_tokens` is `output_tokens_details.thinking_tokens`. A token value that is absent, a boolean, or not a non-negative integer is `null`, and so are all five without `usage` (for example with `--record-only`). `effort` is the value passed to the CLI, or `null` when there is none (Gemini routes carry it in the model name) or it is not `low`, `medium`, `high`, `xhigh` or `max`. The run's exit code does not change, and no prompt, response or error text is stored.
- **`S31.7b`:**
  - **Given:** records with and without the new fields.
  - **When:** `ai-workflow metrics --json` runs.
  - **Then:** a `usage` list has one entry per `agent`, `model`, `effort` and `prompt_id`, with exactly those four keys and `runs`, `failed_runs` (exit code not `0`), `quota_failures` (exit code `6`), `runs_with_usage` (at least one token value that is not `null`), and the five token fields of `S31.7a`, each with the sum of its values, or `0` when there are none. A missing `effort` counts as `null`. Existing keys do not change, and the text output has one line per entry.

### `S31.8`: Rules and documentation
- **`S31.8a`:**
  - **Given:** `GLOBAL_RULES.md`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `GLOSSARY.md`, the two templates in Surfaces, and the skills `sdlc-model-router`, `sdlc-orchestrator`, `sdlc-intake-and-spec` and `sdlc-tdd-builder`.
  - **When:** they are read after the change.
  - **Then:** none says that a review by the other vendor is mandatory. `GLOBAL_RULES.md` and `sdlc-model-router` say that the other vendor is preferred, that `auto` switches when it has no quota, and that a same-vendor Tier 3 audit needs human confirmation. The review commands in the skills use `--reviewer auto` or no `--reviewer`, and the model table of `sdlc-model-router` matches `S31.1`. `validate_schemas.py` exits `0`, and so does `verify_budgets.py` in a throwaway `HOME` prepared with `sync-links`.
- **`S31.8b`:**
  - **Given:** `docs/adr/0013-flexible-reviewer.md`.
  - **When:** it is read.
  - **Then:** it records the decision, the rejected alternatives and the loss of independence, and says which part of ADR 0008 it replaces.

---

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | With `auto`, at most one `agy usage` call per review, limited to 15 s (about 5 s measured). The `Stop` gate makes none. |
| **Security** | Reviewers stay read-only with the same permissions. For agents behind the hooks, accepting a same-vendor Tier 3 audit needs human authorization (see `R5`). |
| **Accessibility** | N/A: command-line tooling only. |
| **Privacy/PII** | Telemetry gains numbers and the effort level only, and stays local. Reviews go to the two vendors already in use. |
| **Availability** | A used-up quota at one vendor does not stop reviews while the other has quota. |
| **Cost** | No new paid service. Challenges and Tier 2 audits use cheaper models; `S31.7` measures the result. |
| **Compatibility** | Existing receipts, telemetry records and `--reviewer gemini\|agy\|claude` keep working. `ai-delegate` gains exit code `6`. |

---

## 5. Risks, Edge Cases & Failure Modes

- **R1 — Less independence:** a model may share the blind spots of the author's vendor. The review still runs in a separate read-only session, the other vendor is preferred, and Tier 3 needs a human to accept it.
- **R2 — Cheaper challenges find less:** `sonnet` and Neon may miss defects that Carbon high finds. The Tier 3 audit keeps the strongest models. Compare the failed audit rounds before and after; reverting is a change to `model-routing.json`.
- **R3 — A vendor rewords its quota error:** the run then fails as it does today, with no switch. It never yields a false verdict.
- **R4 — Quota used up during a review:** the tokens spent so far are lost, and the alternative starts from the beginning. The `0.05` limit in `S31.3a` makes this less likely; it is an estimate, not a measurement.
- **R5 — The confirmation can be bypassed outside the hooks:** an agent without the guard, or one that edits the receipt file, could confirm by itself. The same already applies to `--force-round` and to every receipt.
- **Rollback:** `git revert -m 1` of the merge commit. Receipts with the new field stay readable, because the reader ignores unknown fields.

---

## 6. Boundaries & Out of Scope

- **In Scope:** `S31.1`–`S31.8`.
- **Out of Scope:**
  - Claude models through `agy`. They have their own quota, but `ai-delegate` treats the CLI and the vendor as one thing. Separating them is a follow-up.
  - Specialized reviewers and escalation (Spec 032); incremental review rounds and smaller review context (Spec 033).
  - Quota checks for builder delegations, and quota used directly in Antigravity or Claude Code sessions.
  - A finer triage of what counts as Tier 3.
