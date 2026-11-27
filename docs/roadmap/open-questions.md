# Open Human Decisions (`open-questions.md`)

- **Date:** `2026-11-27`
- **Status:** `Resolved — Approved by fede (2026-11-27)`

> **Human Decisions Recorded (2026-11-27):**
> - `OQ-1`..`OQ-8`: All recommended options approved (for `OQ-3`, Wave 1/2 order sets build order only and never restricts dynamic per-project pack selection).
> - `OQ-9`: Phase 0 Hygiene cleanup permission confirmed.

---

### OQ-1 · Priority CI Provider (`specs/008`, `C-06`)
- **Options:**
  1. **GitHub Actions + GitLab CI both from v3.0 (Recommended):** Both templates execute the exact same 10-verb Command Contract, so maintaining thin YAML wrappers for both has low overhead and leverages the user's prior GitLab CI DevSecOps experience.
  2. **GitHub Actions only first:** Faster initial slice; add GitLab CI in v3.x.
  3. **GitLab CI only first:** Best if all active projects live on GitLab.
- **Blocks:** `specs/008` Slice T3.

### OQ-2 · Target Cloud Provider for `infra` Pack (`specs/010`, `C-08`, `ADR 0006`)
- **Options:**
  1. **Local-first (`docker-compose` / `k3d` + provider-agnostic OpenTofu) first, then AWS/GCP on demand (Recommended):** Zero cloud billing risk, testable offline, and immediately useful for existing Dockerized projects.
  2. **AWS first (OpenTofu + OIDC + ECS/RDS/S3).**
  3. **GCP first (OpenTofu + Workload Identity + Cloud Run/Cloud SQL).**
  4. **Azure first.**
- **Blocks:** `specs/010` Slice T1.

### OQ-3 · Priority Order of Language & Domain Packs (`specs/007`, `A-02`)
- **Options:**
  1. **Wave 1: `core`, `lang-python` (FastAPI), `lang-ts` (React/Node), `api`, `web`; Wave 2: `lang-go`, `mobile` (React Native), `lang-java`, `infra`, `data`, `ai-app` (Recommended):** Matches the user's highest-frequency stacks first while validating pack composition early.
  2. **All packs as minimal skeletons in v3.0:** Broader upfront breadth, shallower per-stack depth.
- **Blocks:** `specs/007` Slice T2.

### OQ-4 · Default Task Runner for Command Contract (`specs/001`, `A-03`, `ADR 0003`)
- **Options:**
  1. **`just` primary + `Makefile` fallback (Recommended):** Clean syntax and argument handling via `justfile`, with zero-install `Makefile` fallback (`make` is already installed on this Linux host).
  2. **`make` only:** Zero extra binary install, but `.PHONY` and tab/quoting ergonomics are weaker.
  3. **`mise tasks`:** Unifies runtime version pinning + task runner, but requires adopting `mise` across all repos.
- **Blocks:** `specs/001` Slice T1.

### OQ-5 · Mechanical Enforcement Rollout Mode (`specs/003`, `A-04`, `ADR 0004`)
- **Options:**
  1. **Staged: `warn` for 1 week / pilot project, then `block` (Recommended for spec/diff gates), with immediate `block` on hard safety rules (`--yolo`, `tofu apply`, `git push`, `gentle-ai review mode`):** Eliminates false-positive friction while immediately sealing catastrophic actions.
  2. **`warn` only everywhere initially:** Zero friction, but leaves hard safety rules unblocked until flipped.
  3. **`block` immediately everywhere:** Strongest guarantee, highest risk of early hook friction.
- **Blocks:** `specs/003` Slice T1/T3.

### OQ-6 · Local Telemetry Scope & Retention (`specs/013`, `E-02`)
- **Options:**
  1. **Metadata-only local JSONL (`~/.local/state/ai-workflow/telemetry.jsonl`), 180-day rotation, opt-out via `AI_WORKFLOW_TELEMETRY=off` (Recommended):** Records only `timestamp`, `project_hash`, `spec`, `task`, `tier`, `models`, `iterations`, `verifier_findings`, `escaped_defect`; zero source code, zero prompts, zero network egress.
  2. **Project-local only (inside `specs/<slug>/handoff.md`):** Simpler, no cross-project routing analytics.
  3. **Disabled by default (opt-in):** Maximum minimalism.
- **Blocks:** `specs/013` Slice T2.

### OQ-7 · Antigravity Hook Fallback Strategy (`specs/003`, `ADR 0004`)
- **Context:** Baseline verification **confirmed** Antigravity natively supports `hooks.json` with `PreToolUse` (`agy-customizations/docs/hooks.md`), so parity is achievable. However, the exact `PreToolUse` stdin JSON schema for `run_command` / `edit_file` must be empirically verified in `003:T1`.
- **Options:**
  1. **Shared script via native `hooks.json` `PreToolUse`, falling back to `lefthook` + CI gate only if a specific Antigravity tool payload lacks file-path fields (Recommended).**
  2. **Accept documented asymmetry (Claude Code `PreToolUse` + Antigravity git-hook/CI-only).**
- **Blocks:** `specs/003` Slice T3.

### OQ-8 · Quality & Security Blocking Thresholds (`specs/005`, `specs/006`)
- **Recommended Defaults (confirm or adjust):**
  - **Diff Mutation Score (`C-04`):** `>= 70%` on changed lines (advisory in v2.7, blocking in v3.0).
  - **Diff Line Coverage (`C-04`):** `>= 80%` on changed lines.
  - **DevSecOps Merge Block (`C-05`):** Block on **`Critical` + `High`** (with `.security-exceptions.yml` expiring-waiver escape hatch); `Medium` opens a tracked ticket; `Low` is advisory.
- **Blocks:** `specs/005` Slice T2, `specs/006` Slice T1.

### OQ-9 · Phase 0 Hygiene Cleanup Approval (`P-01`, `P-03`, `P-06`, `P-09`)
- Confirm permission to (a) inspect/clean the literal `API_KEY` in `~/.gemini/config/projects/cc2f36fa-8645-4f83-91ab-bf8e107dc0d0.json`, (b) remove duplicate Engram registration in Claude Code (keep plugin `engram@engram` OR `~/.claude.json` `mcpServers.engram`), and (c) decide whether to disable overlapping `agent-skills` plugin entries in Antigravity (currently 105 skills) and whether to update `gentle-ai` binary `4.5.0 -> 5.1.0`.
