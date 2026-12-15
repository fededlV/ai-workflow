# Tasks: `020-agy-headless-plan-permissions`

- **Spec:** [spec.md](./spec.md)
- **Risk Tier:** Tier 3 (Critical — touches `bin/ai-delegate`)

## Task Slices

### T0 — Empirical Probes, Cross-Vendor Spec-Challenge & Human Approval Gate
- **Scope:**
  - Extract exact denied command from `b79dca5a-1937-4b4f-b077-ee4a55cecd8f` (`handoff.md`).
  - Run read-only empirical probes on `agy 1.5.30` (`toolPermission` validation, `permissions.deny: ["command(*)"]` hard-deny without `CancelCascadeInvocation`).
  - Run cross-vendor Spec-Challenge with Claude (`ai-delegate claude --prompt-id architect/spec-challenge --spec 020-agy-headless-plan-permissions --task T0 --tier 3`) until `READY FOR APPROVAL`.
- **Gate:** Human confirms `Status: Approved` in `spec.md`. No implementation slice below starts before approval.

### T1 — Failing Tests First (Red)
- **Scope:**
  - Add failing tests for `S20.1` (isolated `HOME`, mock `agy`/`claude` argv capture + `jq` validation of `{"permissions":{"allow":[],"deny":["command(*)"]}}`, absence on `edit`/`claude`) and `S20.2` (`CANCELED`/`ERROR`/`TIMEOUT` exit `7`, object `.error` rendering, empty `stdout`, non-JSON safety, `SUCCESS` envelope) in `tests/test_t2_ai_delegate.sh`.
- **Verification:** `bash tests/test_t2_ai_delegate.sh` fails on `S20.1`/`S20.2` while existing `S2.1–S2.4` assertions stay green.
- **Size:** ~90 authored lines.

### T2 — Zero-Shell `--settings` & Exit Code `7` Handling (`bin/ai-delegate`)
- **Scope:**
  - Emit `--settings '{"permissions":{"allow":[],"deny":["command(*)"]}}'` on `AGENT="gemini"` when `RESOLVED_ROLE_MODE="plan"`.
  - Fail closed on any non-empty `.status != "SUCCESS"` safely under `set -euo pipefail`, emit sanitized single-line `DELEGATE_STATUS_ERROR` on `stderr`, suppress raw JSON on `stdout` when `.response` is empty, promote `CLI_RC=7` when `CLI_RC == 0`, and document exit code `7` in `usage_help`.
- **Verification:** `bash -n bin/ai-delegate` && `bash tests/test_t2_ai_delegate.sh` (`S20.1`, `S20.2` green) + live `S20.5` probe (without `--spec`, recording `conversation_id` in `handoff.md`).
- **Size:** ~35 authored lines.

### T3 — Prompt Update `architect/spec-challenge@v2` (Red → Green)
- **Scope:**
  - Red check: assert `bin/ai-workflow prompts resolve architect/spec-challenge` does not yet contain `Unverified (shell denied in headless mode)`.
  - Add `v2` (`status: accepted`, `current: v2`) to `prompts/architect/spec-challenge.md` with Parent-evidence + `Unverified (shell denied in headless mode)` fallback.
- **Verification:** `S20.3` (`prompts resolve --meta`, `validate_schemas.py`, `test_t1_prompts.sh`) and `S20.4` (`run_all.sh`, `verify_budgets.py`, `git status --short`).
- **Size:** ~25 authored lines.

### T4 — Cross-Vendor Adversarial Diff Review
- **Scope:** Parent runs `bash tests/run_all.sh` and `python3 -B tests/verify_budgets.py`, then passes outputs + `git diff` to Claude (`ai-delegate claude --prompt-id reviewer/adversarial-diff-review --spec 020-agy-headless-plan-permissions --task T4 --tier 3`). Resolve any Critical/High findings and re-verify.
