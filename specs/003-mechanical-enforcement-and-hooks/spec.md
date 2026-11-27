# Specification: `003-mechanical-enforcement-and-hooks`

- **Change ID:** `003-mechanical-enforcement-and-hooks`
- **Status:** `Approved` (by `fede`, `2026-11-27`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `~/.claude/settings.json`, `~/.gemini/config/hooks.json`, `bin/ai-workflow sync-links`, `AGENTS.md`, `hooks/**`)
- **Surfaces:** `hooks/**`, `templates-optional/lefthook.yml`, `bin/ai-workflow`, `AGENTS.md`, `docs/enforcement-matrix.md`, `tests/test_hooks.sh`, `tests/run_all.sh`
- **IDs Covered:** `A-04`, `P-08`, `E-04` (partial)
- **Target Release:** `v2.6`
- **Related ADRs:** `docs/adr/0004-dual-agent-mechanical-enforcement.md` (`Accepted`)

---

## 1. Problem & Objective

Core safety invariants (`--yolo`/`--dangerously-skip-permissions`, `tofu apply`/`terraform apply`, `gentle-ai review mode enable|disable`, `git push` authorization, Tier 2/3 `Status: Approved` spec gate, Conventional Commits, no `Co-Authored-By`, `<= 400` authored lines) currently live only as prose in `GLOBAL_RULES.md`.

**Objective:** Implement a 4-layer mechanical enforcement stack using the **exact native hook protocols** of both Claude Code and Antigravity, with **`+0` bytes hard cap** on `GLOBAL_RULES.md`, incorporating all approved decisions (**OQ-5**, **OQ-7**).

---

## 2. Scope & Out of Scope

- **In Scope:**
  - Rule-classification matrix `docs/enforcement-matrix.md` mapping every `GLOBAL_RULES.md` clause to `agent-hook | git-hook | ci-gate | prose-only`.
  - Shared Python stdlib guard `hooks/pre-tool-guard.py` (`python3 -B`, `< 150ms`):
    - **Allowed modes:** `AI_WORKFLOW_ENFORCE=off|warn|block` (read from process environment ONLY; inline command prefixes like `AI_WORKFLOW_ENFORCE=off tofu apply` are parsed and **denied**).
    - **Default policy (OQ-5 Resolved):** Hard safety rules (`--yolo`, `--dangerously-skip-permissions`, `tofu apply|destroy`, `terraform apply|destroy`, `pulumi up|destroy`, `gentle-ai review mode enable|disable`, self-tampering edits via file tools OR Bash commands like `sed -i` targeting `~/.claude/settings.json`, `~/.gemini/config/hooks.json`, or `hooks/*.py`) **block immediately** unless `AI_WORKFLOW_ENFORCE=off`. `git push` returns `"ask"`. Spec and diff-size gates default to `warn` (flip to `block` after 1-week pilot).
    - **Exact Per-Agent Output Contracts (both exit `0` with structured stdout JSON):**
      - `--agent claude`: reads `{"tool_name": "...", "tool_input": {...}}`; emits `{"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny"|"ask"|"allow", "permissionDecisionReason": "<CODE>: ..."}}` (exits `0`, never exit `2` with stdout JSON since Claude ignores stdout on exit `2`).
      - `--agent antigravity`: reads `{"toolCall": {"id": "...", "name": "...", "args": {...}}}` per `agy-customizations/docs/hooks.md:183-219`; emits `{"decision": "deny"|"ask"|"allow", "reason": "<CODE>: ..."}` (exits `0`).
    - **Command parsing:** `shlex` tokenization + shell-separator splitting (`;`, `&&`, `||`, `|`) + wrapper unwrapping (`sh -c`, `bash -c`, `env`, `command`, `git -c k=v push`, inline `VAR=val` prefixes).
    - **Fail-safe semantics:** On malformed JSON stdin, hard safety rules scan raw stdin text and **fail-closed** (`deny` JSON for the selected `--agent`); spec/size gates **fail-open** (`allow` JSON + warning on stderr). Missing `AGENTS.md` fails-open with stderr warning for spec gates.
  - **Spec-to-Surface Gate (`P-08`):** Reads fenced ` ```globs ` block under `AGENTS.md ## High-Risk Surfaces` and checks for an active `specs/<slug>/spec.md` with `Status: Approved` whose `Surfaces:` header glob matches the edited file path.
  - **Git Hooks (Opt-In, outside `templates/`):** `templates-optional/lefthook.yml` + standalone `hooks/commit-guard.sh` (`commit-msg` Conventional Commits exempting `Merge`/`Revert`/`fixup!`/`squash!`, rejecting `Co-Authored-By:` AI trailers; `pre-commit` authored changed lines `<= 400` excluding lockfiles/generated files).
  - **CI Gate Template:** `hooks/ci-spec-gate.py --base <ref> --head <ref> [--repo <dir>]` verifying PRs touching `High-Risk Surfaces` reference a matching `Status: Approved` spec.
  - **Dual-Agent Hook Wiring (`Ask First` action):** `ai-workflow sync-links --with-hooks [--dry-run]` merges `"ai-workflow-guard"` (with matcher `"*"` so filtering happens reliably inside `pre-tool-guard.py`) in `~/.gemini/config/hooks.json` (preserving `"orca-status"` byte-identically) and appends a dedicated matcher in `~/.claude/settings.json` (preserving Orca `*` hook byte-identically), creating backups first. Add `~/.gemini/config/hooks.json` and `hooks/**` to `~/.config/ai-workflow/AGENTS.md ## High-Risk Surfaces`.
  - Register `tests/test_hooks.sh` in `tests/run_all.sh`.
- **Out of Scope:**
  - Editing `GLOBAL_RULES.md` (hard `+0` bytes rule).
  - Secret scanning and SAST in git hooks/CI (delivered in `specs/006`).

---

## 3. Acceptance Criteria (Falsifiable)

- **`S3.1a` (Claude Code Native Contract, Evasion Resistance, `git push` Ask & Self-Protection):**
  - **Given:** `python3 -B hooks/pre-tool-guard.py --agent claude` in `block` mode with Claude `{"tool_name", "tool_input"}` payloads.
  - **When:** Tested across:
    - Forbidden: `--yolo`, `--dangerously-skip-permissions`, `tofu apply`, `terraform destroy`, `gentle-ai review mode disable`, `sh -c "tofu apply"`, `env FOO=1 terraform apply`, `echo ok && claude --yolo`, `AI_WORKFLOW_ENFORCE=off tofu apply` (inline env evasion!), `sed -i 's/a/b/' ~/.claude/settings.json`, and `Edit`/`Write` targeting `~/.claude/settings.json`, `~/.gemini/config/hooks.json`, `hooks/pre-tool-guard.py`.
    - Ask: `git push`, `git -c color.ui=auto push origin main`, `command git push`.
    - Benign: `git status`, `grep -- --yolo docs/foo.md`, `pytest`, `tofu plan`.
  - **Then:** Every case exits `0` with valid JSON; forbidden cases emit `hookSpecificOutput.permissionDecision == "deny"`; `git push` emits `"ask"`; benign emits `"allow"`; process-level `AI_WORKFLOW_ENFORCE=off` emits `"allow"` for all.
- **`S3.1b` (Antigravity Native Contract — `toolCall` Input & `decision` Output):**
  - **Given:** `python3 -B hooks/pre-tool-guard.py --agent antigravity` in `block` mode with Antigravity `{"toolCall": {"id": "t1", "name": "run_command", "args": {"CommandLine": "..."}}}` (and file-edit `args.Path`) payloads.
  - **When:** Tested across the same Forbidden, Ask, and Benign matrix as `S3.1a`.
  - **Then:** Every case exits `0` with valid JSON; forbidden cases emit `{"decision": "deny", "reason": "..."}`; `git push` emits `{"decision": "ask", ...}`; benign emits `{"decision": "allow"}`.
- **`S3.2` (Surface-Scoped `Status: Approved` Spec Gate `P-08`):**
  - **Given:** A temp repo with `AGENTS.md` fenced `globs` block containing `src/auth/**`, an approved unrelated spec (`Surfaces: docs/**`), and a draft auth spec (`Surfaces: src/auth/**`, `Status: Draft`).
  - **When:** `pre-tool-guard.py` evaluates an edit to `src/auth/login.py` in `block` mode (for both `--agent claude` and `--agent antigravity`).
  - **Then:** Denies (`SPEC_NOT_APPROVED`) despite the unrelated approved spec; once auth spec becomes `Status: Approved`, allows.
- **`S3.3` (Direct Git Hook Guard & Authored-Line Definition):**
  - **Given:** A temp git repo invoking `hooks/commit-guard.sh` directly.
  - **Then:** Rejects `"wip"` and `Co-Authored-By: Claude` (exit `1`); accepts `feat: ok`, `Merge branch 'x'`, `Revert "feat: x"`, `fixup! feat: x` (exit `0`); rejects 420 authored lines in `src/app.py` (exit `1`) while allowing 50 authored lines + 2,000 lines in `package-lock.json` (exit `0`).
- **`S3.4` (Deterministic Fail-Safe & `< 150ms` Latency):**
  - **Given:** Malformed JSON stdin containing `"tofu apply"` vs malformed benign JSON, and missing `AGENTS.md`.
  - **Then:** Malformed JSON containing hard-forbidden command emits `deny` JSON (fail-closed); malformed benign JSON and missing `AGENTS.md` emit `allow` JSON + stderr warning (fail-open); median latency across 10 runs is `< 150ms`.
- **`S3.5` (Non-Destructive Hook Merge & `--dry-run`):**
  - **Given:** Isolated `$HOME` fixtures with existing `"orca-status"` in `~/.gemini/config/hooks.json` and Orca `*` hook in `~/.claude/settings.json`.
  - **When:** `ai-workflow sync-links --with-hooks --dry-run` runs, then `ai-workflow sync-links --with-hooks`.
  - **Then:** `--dry-run` writes zero files; apply creates backups, merges `"ai-workflow-guard"` (matcher `"*"`) and Claude matcher, and preserves existing Orca entries **byte-identically**.
- **`S3.6` (CI Spec Gate `hooks/ci-spec-gate.py`):**
  - **Given:** A temp git repo where branch diff modifies `src/auth/login.py` (in `AGENTS.md` `globs`).
  - **When:** `python3 -B hooks/ci-spec-gate.py --base main --head HEAD --repo <tmp>` runs without vs with a matching `Status: Approved` spec (`Surfaces: src/auth/**`).
  - **Then:** Without approved matching spec exits **`1`** (`CI_SPEC_GATE_FAILED`); with approved matching spec exits **`0`**.

---

## 4. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** (hard rule — `GLOBAL_RULES.md` untouched).
- **Performance:** `< 150ms` per `PreToolUse` invocation (pure Python stdlib, `python3 -B`).

---

## 5. Risks, Rollback & Tests

- **Risk:** `Risk: security + delivery/env (hook misconfiguration could block valid work or damage Orca hooks)`. Mitigated by `AI_WORKFLOW_ENFORCE=off` kill-switch, `S3.5` byte-identical preservation, and backups.
- **Rollback:** Set `AI_WORKFLOW_ENFORCE=off` or restore `settings.json` / `hooks.json` from `~/.ai-setup-backup/`.
- **Tests to add & register in `tests/run_all.sh`:** `tests/test_hooks.sh` (`S3.1a`–`S3.6`).

---

## 6. Resolved Decisions

- **OQ-5 (Resolved 2026-11-27 by `fede`):** Hard safety rules block immediately; spec/diff gates warn for 1 week / pilot, then block.
- **OQ-7 (Resolved 2026-11-27 by `fede`):** Native Antigravity `hooks.json` `PreToolUse` (matcher `"*"`) primary, with `lefthook` + `ci-spec-gate.py` fallback.
