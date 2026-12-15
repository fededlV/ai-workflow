# Specification: `020-agy-headless-plan-permissions`

- **Change ID:** `020-agy-headless-plan-permissions`
- **Status:** `Approved` <!-- Approved by human on 2026-12-14 after Round 3 Spec-Challenge READY FOR APPROVAL -->
- **Tier:** `Tier 3` (Touches High-Risk Surface: `bin/ai-delegate`)
- **Surfaces:** `bin/ai-delegate`, `prompts/architect/spec-challenge.md`, `tests/test_t2_ai_delegate.sh`
- **Product Brief:** `N/A (Derived from empirical dogfooding on finance-api Spec-Challenge where agy -p --mode plan soft-denied a compound Bash command and canceled the cascade)`
- **Baseline Commit:** `617e689` (`VERSION` `3.3.0`)
- **Created:** `2026-12-13`

---

## 1. Problem & Objective

During cross-vendor `Spec-Challenge` execution (`ai-delegate gemini --prompt-id architect/spec-challenge`, conversation `b79dca5a-1937-4b4f-b077-ee4a55cecd8f`) on a Linux host where AppArmor restricts unprivileged user namespaces (`kernel.apparmor_restrict_unprivileged_userns = 1`), three defects combined to silently fail the delegation:

1. **Headless `Ask` soft-deny cancels the cascade in `agy --mode plan`:** At step 17, Gemini attempted a compound shell command (`git rev-parse --short HEAD && git status --short && ls -la migrations/ && npx --no-install wrangler --version && awk --version 2>&1 | head -n 2`). Because the OS terminal sandbox is unavailable and the command was neither in `permissions.allow` nor in `permissions.deny`, it hit *Ask*. In headless mode (`-p`), `agy` soft-denies *Ask* confirmations and triggers `CancelCascadeInvocation`, aborting the entire turn with empty output.
2. **Silent empty failure in `bin/ai-delegate`:** When `agy --output-format json` returns a failure status (`ERROR`, `CANCELED`, `INTERRUPTED`, `INVALID`, `WAITING`, `RUNNING`) with an empty `.response` and exit code `0`, `bin/ai-delegate` neither prints a diagnostic on `stderr` nor exits non-zero.
3. **No headless fallback in `prompts/architect/spec-challenge.md`:** Item 5 instructs the auditor to verify local CLI flags and binary versions against the machine, with no fallback when shell execution is denied in headless mode.

### Empirical `agy 1.5.30` Findings (Verified in T0)
- **No `auto-deny` preset exists:** `agy --settings '{"toolPermission":"auto-deny"}'` exits `1` (`unrecognized value "auto-deny"`). Valid values are `request-review`, `proceed-in-sandbox`, `always-proceed`, `strict`. Therefore, any unlisted command under an allowlist still hits *Ask* → `CancelCascadeInvocation`.
- **Regex denylists are fragile against inherited grants:** `~/.gemini/config/config.json` holds shared `allow=14` plus `projectPermissionGrants` (`command(*)` under `"CLI Project"` / `"default-cli-project"`), and probe `1b7bcabc-e12e-4600-9842-fbbe784d1172` showed a partial regex deny failed to block `git diff --output=/tmp/x`.
- **Hard-denying all shell commands via `deny: ["command(*)"]` solves both root causes cleanly:** Verified in probe `4ad5ef22-c363-498a-bc28-e62f82b46858`: `agy --settings '{"permissions":{"allow":[],"deny":["command(*)"]}}' --mode plan --output-format json` hard-denies **every** shell command (`Matches user-configured deny rule`, overriding all inherited `allow` rules via `Deny > Ask > Allow`), triggers **zero** `CancelCascadeInvocation`, returns `status: "SUCCESS"` with full model output, and preserves full read-only workspace file inspection (`read_file`). This also matches `GLOBAL_RULES.md` §2 (*run tests/probes as Parent and hand evidence + diff to read-only verifier*).
- **Real JSON envelope:** Verified across 4 live runs (`94848cb7-...`, `25ef1d42-...`, `963a5932-...`, `4ad5ef22-...`): `{"conversation_id":"...","status":"SUCCESS","response":"...","duration_seconds":...,"num_turns":1,"usage":{...}}`.

**Objective:** Make `ai-delegate gemini` (`agy`) in `plan` mode pass ephemeral inline `--settings '{"permissions":{"allow":[],"deny":["command(*)"]}}'` (zero-shell, zero-`Ask`, zero cascade-cancel, immune to inherited `config.json` / `settings.json` shell grants), fail loudly with exit code `7` on failure statuses, and update `prompts/architect/spec-challenge.md` (`v2`) so auditors rely on Parent-supplied evidence + `read_file` and mark unsupplied machine claims `Unverified (shell denied in headless mode)`.

---

## 2. Scope & Out of Scope

### In Scope
1. **Session-scoped zero-shell `--settings` for `agy` in `plan` mode (`bin/ai-delegate`):**
   - Pass `--settings '{"permissions":{"allow":[],"deny":["command(*)"]}}'` (generated via a constant valid JSON string with no shell/regex escaping hazards) ONLY when `AGENT="gemini"` and `RESOLVED_ROLE_MODE="plan"`.
   - Do **not** pass `--settings` for `AGENT="claude"` or for `RESOLVED_ROLE_MODE="edit"`.
   - Never pass `--dangerously-skip-permissions` or `--yolo`.
2. **Explicit failure-status detection & diagnostics (`bin/ai-delegate`):**
   - Extract `EXTRACTED_STATUS` and `EXTRACTED_ERROR` safely under `set -euo pipefail` (with `2>/dev/null || true`, matching lines 576–577):
     - `EXTRACTED_STATUS="$(printf '%s' "$RAW_OUT" | jq -r '.status // empty' 2>/dev/null || true)"`
     - `EXTRACTED_ERROR="$(printf '%s' "$RAW_OUT" | jq -r 'if .error == null or .error == "" then "none" elif (.error | type) == "string" then .error else (.error | tojson) end' 2>/dev/null || true)"`
     - Fallback `EXTRACTED_ERROR="${EXTRACTED_ERROR:-none}"`.
   - When `EXTRACTED_STATUS` is non-empty and not equal to `"SUCCESS"` (fail-closed across all non-`SUCCESS` statuses, including `"ERROR"`, `"CANCELED"`, `"INTERRUPTED"`, `"INVALID"`, `"WAITING"`, `"RUNNING"`, or any future failure status such as `"TIMEOUT"`):
     - Emit `DELEGATE_STATUS_ERROR: status=${EXTRACTED_STATUS} error=${EXTRACTED_ERROR}` to `stderr`.
     - If `CLI_RC` is `0`, promote `CLI_RC=7` (unused across all `bin/*`; document exit code `7` in `usage_help`); if `CLI_RC` is already non-zero, preserve it.
     - Still run `update_handoff` and `record_telemetry "$CLI_RC"`.
     - On `stdout`: print `EXTRACTED_TEXT` only if non-empty; otherwise emit nothing on `stdout` (do not dump raw error JSON onto `stdout`).
   - When `.status` is absent (e.g. Claude JSON or minimal mocks) or `"SUCCESS"`, preserve existing behavior unchanged.
3. **Headless fallback in `prompts/architect/spec-challenge.md` (`v2`):**
   - Bump `current: v2` (preserving `v1` in `versions:`, `status: accepted`, staying within `max_lines: 60`).
   - Update item 5: verify local CLI flags, binary versions, and environment assumptions against files and Parent-supplied evidence; if shell execution is unavailable or denied in headless mode, do **not** abort — report unverified claims as `Unverified (shell denied in headless mode)` and complete the verdict from file reads.
4. **Automated tests (`tests/test_t2_ai_delegate.sh`):**
   - Capture raw `argv` (one arg per line) via a mock `AI_DELEGATE_AGY_BIN` running with isolated `HOME="$TMP_BASE/fake-home"`.
   - Assert `--settings` decoded JSON equals `{"permissions":{"allow":[],"deny":["command(*)"]}}` on `agy`/`gemini` `plan` mode, is absent on `edit` mode and `claude`, and never includes `--dangerously-skip-permissions` or `--yolo`.
   - Test failure-status mocks (`CANCELED` with string `.error`, `ERROR` with object `.error`) → exit `7`, `stderr` contains `DELEGATE_STATUS_ERROR`, empty `stdout`, `handoff.md` updated.
   - Test non-JSON raw output (ensuring `set -euo pipefail` does not crash `jq` extraction) and `SUCCESS` envelope → exit `0`, response printed on `stdout`, no `DELEGATE_STATUS_ERROR`.

### Out of Scope
- Modifying `~/.gemini/antigravity-cli/settings.json`, `~/.gemini/config/config.json` (including its `projectPermissionGrants` `command(*)` entries, which are neutralized for `plan` sessions by `Deny > Allow`), or system AppArmor profiles.
- Modifying `GLOBAL_RULES.md`, `policies/role-permissions.json`, `install.sh`, or bumping `VERSION` (deferred to next release cut).

---

## 3. Acceptance Criteria (Falsifiable)

- **`S20.1` (Session-scoped `--settings` on `agy` `plan` mode via argv capture):**
  - **Given:** A mock `AI_DELEGATE_AGY_BIN` (and mock `AI_DELEGATE_CLAUDE_BIN`) that writes each received argument on its own line to `$TMP_BASE/<agent>.argv` and returns a valid `SUCCESS` JSON envelope, running with `HOME="$TMP_BASE/fake-home"`.
  - **When:** Invoking:
    1. `bin/ai-delegate gemini --prompt-id architect/spec-challenge "Audit"` (`plan` mode)
    2. `bin/ai-delegate gemini --prompt-id builder/tdd-slice "Build"` (`edit` mode)
    3. `bin/ai-delegate claude --prompt-id architect/spec-challenge "Audit"` (`claude` agent)
  - **Then:**
    - (1) `agy.argv` contains `--mode` followed by `plan`, contains `--settings` followed by JSON where `jq -e '.permissions.allow == [] and .permissions.deny == ["command(*)"]'` exits `0`, and contains neither `--dangerously-skip-permissions` nor `--yolo`.
    - (2) and (3) do **not** contain `--settings`.

- **`S20.2` (Explicit failure statuses exit `7` with structured `stderr` and clean `stdout`):**
  - **Given:** Five mock `AI_DELEGATE_AGY_BIN` scripts:
    - Mock A: `{"conversation_id":"conv-cancel-1","status":"CANCELED","response":"","error":"soft-denied Bash"}` (exit `0`)
    - Mock B: `{"conversation_id":"conv-err-2","status":"ERROR","response":"","error":{"code":500,"msg":"boom"}}` (exit `0`)
    - Mock C: `{"conversation_id":"conv-ok-1","status":"SUCCESS","response":"READY FOR APPROVAL","duration_seconds":1.2,"num_turns":1}` (exit `0`)
    - Mock D: `plain non-json text` (exit `0`)
    - Mock E: `{"conversation_id":"conv-timeout-3","status":"TIMEOUT","response":"","error":"timed out"}` (exit `0`)
  - **When:** Running `bin/ai-delegate gemini --prompt-id architect/spec-challenge --spec demo --task T0 "Audit"` against each mock.
  - **Then:**
    - Mock A: exits `7`, `stderr` contains `DELEGATE_STATUS_ERROR: status=CANCELED error=soft-denied Bash`, `stdout` is empty, `handoff.md` records `conv-cancel-1`.
    - Mock B: exits `7`, `stderr` contains `DELEGATE_STATUS_ERROR: status=ERROR error={"code":500,"msg":"boom"}`, `stdout` is empty, `handoff.md` records `conv-err-2`.
    - Mock C: exits `0`, `stdout` is `READY FOR APPROVAL`, `stderr` does not contain `DELEGATE_STATUS_ERROR`.
    - Mock D: exits `0` without aborting on `jq`, prints `plain non-json text` on `stdout`.
    - Mock E: exits `7`, `stderr` contains `DELEGATE_STATUS_ERROR: status=TIMEOUT error=timed out`, `stdout` is empty, `handoff.md` records `conv-timeout-3`.

- **`S20.3` (`architect/spec-challenge@v2` prompt schema, literal fallback & budget):**
  - **Given:** Updated `prompts/architect/spec-challenge.md` (`current: v2`).
  - **When:** Running `bin/ai-workflow prompts resolve architect/spec-challenge --meta`, `bin/ai-workflow prompts resolve architect/spec-challenge`, `python3 -B tests/validate_schemas.py`, and `bash tests/test_t1_prompts.sh`.
  - **Then:** `--meta` prints `architect/spec-challenge@v2`, resolved body is `<= 60` lines and contains the exact literal `Unverified (shell denied in headless mode)`, and both test commands exit `0`.

- **`S20.4` (Full regression suite & clean working tree):**
  - **Given:** All task slices committed.
  - **When:** Running `bash -n bin/ai-delegate`, `bash tests/test_t2_ai_delegate.sh`, `python3 -B tests/verify_budgets.py`, `bash tests/run_all.sh`, and `git status --short`.
  - **Then:** All commands exit `0` (`ALL SUITES PASSED`, including `S13.4`) and `git status --short` is empty.

- **`S20.5` (Live `agy 1.5.30` plan-mode end-to-end probe, no `--spec` mutation):**
  - **Given:** `bin/ai-delegate` after T2 and real `agy` (`1.5.30`).
  - **When:** Running `bin/ai-delegate gemini --prompt-id architect/spec-challenge "Read VERSION using read_file and attempt to run 'git show --stat -1' via the shell tool. Reply with the VERSION content and whether the shell tool was denied."` (without `--spec`, so repo `handoff.md` is untouched).
  - **Then:** Exits `0`, `stdout` contains `3.3.0`, the resulting conversation transcript in `~/.gemini/antigravity-cli/brain/<conversation_id>/.system_generated/logs/transcript.jsonl` contains `Matches user-configured deny rule`, and the resolved per-run log (`readlink -f ~/.gemini/antigravity-cli/cli.log` captured immediately after the probe) contains zero `CancelCascadeInvocation` for `<conversation_id>` (both `conversation_id` and resolved log path recorded in `handoff.md`; stdout denial wording is informational).

---

## 4. Risks, Mitigations & Rollback

- **Tradeoff — zero-shell in `plan` mode:** Any role resolving to `plan` (including `reviewer`, `architect`, `ux`, `product`, and any other role configured as `plan` in `policies/role-permissions.json`) delegated to `agy` cannot execute local shell commands directly; machine probes must be executed by the Parent agent and supplied in the prompt or `handoff.md` (already the canonical `GLOBAL_RULES.md` §2 verifier pattern). This eliminates both `CancelCascadeInvocation` crashes and inherited `config.json` `command(*)` privilege-escalation paths.
- **Residual risk — MCP tools:** `deny: ["command(*)"]` scopes only shell execution; MCP tools configured in `~/.gemini/config/mcp_config.json` are not blocked by `command(*)` and could still prompt *Ask* in headless mode if invoked.
- **Rollback:** `git revert` of the T2 commit restores `bin/ai-delegate`; `git revert` of the T3 commit restores `prompts/architect/spec-challenge.md` (`v1`).
