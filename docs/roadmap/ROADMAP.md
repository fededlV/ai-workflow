# Roadmap: `ai-workflow` v2.5 → v3.x (Full-Lifecycle Multi-Agent SDLC)

- **Date:** `2026-11-27`
- **Status:** `Draft` (Awaiting human approval & open-question decisions)
- **Baseline:** `docs/roadmap/00-baseline.md` (`v2.5`, HEAD `65e64d8`, 55/55 tests PASS)

---

## 1. Executive Summary

`ai-workflow` v2.5 provides strong governance, spec-driven TDD, adversarial cross-vendor review, and a compact global token footprint (`4,666 B` Antigravity / `4,823 B` Claude Code, well under the `10,000 B` cap). However, baseline verification across all **46** cataloged IDs confirmed major lifecycle gaps: no unified command contract, prose-only enforcement of safety rules, no repeatable `doctor`, no brownfield/legacy onboarding audit, no modular pack system, and missing DevOps/CI/Container/DevSecOps/Cloud-IaC/SRE/Data/End-of-Life practices. This roadmap closes all confirmed gaps across **Phase 0 (Hygiene)** and **4 incremental releases (`v2.6`, `v2.7`, `v3.0`, `v3.x`)** organized into **13 specs** and **5 structural ADRs**, adding **`+0` bytes** to global rules by routing all new capabilities into mechanical checks, templates, pack-scoped skills, and versioned prompts.

---

## 2. Phase 0 — Environment Hygiene (Before v2.6 Implementation)

All items verified in `docs/roadmap/00-baseline.md` (human-approved actions only):
1. **`P-01` (Secret Hygiene):** Inspect and remediate the literal `API_KEY` (len=13) detected in `~/.gemini/config/projects/cc2f36fa-8645-4f83-91ab-bf8e107dc0d0.json` if sensitive.
2. **`P-03` (Duplicate Engram in Claude Code):** *Resolved upstream (verified `2026-12-20`, Spec 025 `A4`).* `engram@engram` plugin `0.1.16` ships no `.mcp.json` and no `mcpServers` entry, so `mcpServers.engram` in `~/.claude.json` is the only Engram MCP registration; the plugin contributes hooks and a skill only.
3. **`P-06` (Antigravity Skill Footprint):** Review the 105 discovered skills in Antigravity (especially semantic overlaps from `agent-skills` vs `sdlc-studio`).
4. **`P-09` (Optional):** Human decision on upgrading `gentle-ai` binary `4.5.0 → 5.1.0` while keeping `installed_agents: []`.

*(Already resolved/superseded: `P-02`, `P-04`, `P-05`, `P-07`; `P-08` moves into `specs/003`.)*

---

## 3. Proposed Releases

### `v2.6` — Foundations, Mechanical Guardrails & Stage 1 DevSecOps *(High Impact, Fast)*
- **Goal:** Establish a stable command contract, repeatable health/secret diagnostics, dual-agent mechanical enforcement, and Stage 1 automated security scanning.
- **Specs:** `001-command-contract-and-spec-nfr` (`A-03`, `C-01`), `002-doctor-and-agent-secret-hygiene` (`A-05`, `D-03`, `P-01/03/06`), `003-mechanical-enforcement-and-hooks` (`A-04`, `P-08`), `006-devsecops-pipeline-and-supply-chain` Stage 1 + `C-03` (`C-05` Stg 1, `C-03`, `B-10`).
- **Release Done Criteria:** `ai-workflow doctor --global --project` exits `0` on clean fixtures; `PreToolUse` guard passes dual-payload tests; Stage 1 scan + secret hygiene test green in `tests/run_all.sh`.
- **Key Risks:** Hook false-positives (`warn`-first rollout mitigates); secret redaction bugs in `doctor`.

### `v2.7` — Brownfield Onboarding, Test Quality, Threat Modeling & Prompt Evals
- **Goal:** Make `ai-workflow` first-class for existing/deployed projects and add objective quality signals for AI-generated tests and prompts.
- **Specs:** `004-brownfield-entry-modes` (`A-01`), `005-testing-threat-modeling-and-evals` (`C-04`, `B-04`, `B-02`, `E-01`).
- **Release Done Criteria:** `project-bootstrap --dry-run` accurately classifies greenfield/in-progress/legacy repos; STRIDE & C4 templates validated; `ai-workflow prompts eval --dry-run` passes golden sets.
- **Key Risks:** Slow mutation testing (mitigated via strict diff-scoping).

### `v3.0` — Modular Packs, DevOps/CI/Containers, Expanded Roles & Agent Security
- **Goal:** Scale cleanly across stacks via `.ai-workflow.yml` packs without context bloat; ship DevOps/CI/Container/Sandbox templates, non-destructive `upgrade`, Product/UX roles, and formal MCP/role-permission governance.
- **Specs:** `007-packs-and-profiles` (`A-02`, `A-06`), `008-devops-ci-containers-and-dev-env` (`C-02`, `C-06`, `C-07`, `B-05`, `B-09`), `006` Stages 2–3 (`C-05` Stg 2–3), `009-expanded-sdlc-roles` (`B-01`, `B-03`, `D-01`, `D-02`, `D-04`).
- **Release Done Criteria:** Wave 1 packs (`core`, `lang-python`, `lang-ts`, `api`, `web`) compose cleanly; `ai-workflow upgrade --dry-run` is idempotent on v2.5 repos; Dockerfiles/CI/devcontainers pass static checks; `ai-delegate` enforces `policies/role-permissions.json`.
- **Key Risks:** Breaking v2.5 projects during upgrade (mitigated by strict never-overwrite + `--dry-run`).

### `v3.x` — Cloud/IaC/FinOps, SRE/Performance, API/Data/Lifecycle & Telemetry
- **Goal:** Complete the full software lifecycle through Cloud IaC, operational SRE/observability, performance, data/API contracts, documentation, decommission, and local empirical telemetry.
- **Specs:** `010-cloud-iac-and-finops` (`C-08`), `011-observability-sre-and-performance` (`C-09`, `C-10`, `B-06`), `012-api-data-docs-and-lifecycle` (`C-11`, `C-12`, `C-13`, `B-07`, `B-08`), `013-workflow-telemetry-and-context-guard` (`E-02`, `E-03`, `E-04`).
- **Release Done Criteria:** OpenTofu `infra` pack enforces plan-only boundary; SRE/perf/data/decommission templates validated; local telemetry & context-footprint budgets active in `doctor`.
- **Key Risks:** Cloud IaC blast radius (mitigated by hard `apply` block + Tier 3 cross-vendor review).

---

## 4. Dependency Graph

```mermaid
flowchart LR
  P0["Phase 0: Hygiene"] --> S002["002 Doctor & Secrets"]
  S001["001 Command Contract & NFR"] --> S002
  S001 --> S004["004 Brownfield Modes"]
  S001 --> S005["005 Testing, STRIDE & Evals"]
  S001 --> S006A["006 DevSecOps Stage 1 & Supply Chain"]
  S002 --> S003["003 Mechanical Hooks"]
  S002 --> S013["013 Telemetry & Context Guard"]
  S003 --> S009["009 Expanded Roles & Agent Sec"]
  S002 --> S009
  S004 --> S007["007 Packs & Upgrade"]
  S007 --> S008["008 DevOps, CI, Containers & Sandbox"]
  S006A --> S008
  S008 --> S006B["006 DevSecOps Stages 2-3"]
  S007 --> S010["010 Cloud IaC & FinOps"]
  S003 --> S010
  S008 --> S010
  S007 --> S011["011 Observability, SRE & Perf"]
  S007 --> S012["012 API, Data, Docs & Lifecycle"]
  S008 --> S012
```

---

## 5. Global Rules Budget Impact Projection

| Release | `GLOBAL_RULES.md` (max 200 L / 24 KB) | Antigravity Global Total (max 10 KB) | Claude `CLAUDE.md` Total (max 150 L / 10 KB) | Delta |
| :--- | :---: | :---: | :---: | :---: |
| **Baseline (`v2.5`)** | 37 L / 3,411 B | 4,666 B | 55 L / 4,823 B | — |
| **`v2.6`** | 33–37 L / `<= 3,411 B` | `<= 4,666 B` | `<= 55 L / 4,823 B` | `-4` to `0` L |
| **`v2.7`** | 33–37 L / `<= 3,411 B` | `<= 4,666 B` | `<= 55 L / 4,823 B` | `+0` L |
| **`v3.0`** | 33–37 L / `<= 3,411 B` | `<= 4,666 B` | `<= 55 L / 4,823 B` | `+0` L |
| **`v3.x`** | 33–37 L / `<= 3,411 B` | `<= 4,666 B` | `<= 55 L / 4,823 B` | `+0` L |

---

## 6. Plan Risks & Mitigations

| Risk | Mitigation |
| :--- | :--- |
| **Tooling sprawl on host** (15 CLIs absent locally) | Graceful local `SKIP` / optional containerized execution (`docker run`); strict enforcement in CI. |
| **Hook friction blocking valid work** | Configurable `AI_WORKFLOW_ENFORCE=warn\|block` (staged rollout per OQ-5) + `< 150ms` stdlib-only Python guard. |
| **Context bloat as skills grow** | Pack-scoped workspace skills (`.agents/skills/`), zero global rule additions, and automated `E-03` footprint warnings in `doctor`. |
| **Tier 3 repo-level elevation** | Any slice touching `bin/ai-workflow`, `bin/ai-delegate`, or `bin/project-bootstrap` follows Tier 3 Spec-Challenge + cross-vendor review per repo `AGENTS.md`. |

---

## 7. Explicitly Out of Scope (What We Decided NOT to Do)

1. **No paid/SaaS-mandatory tools:** All core security, IaC, testing, and CI tools are open source (`gitleaks`, `semgrep`, `osv-scanner`, `trivy`, `syft`, `cosign`, `OpenTofu`, `Checkov`, `k6`, `ZAP`).
2. **No auto-mutating `doctor` or `apply`:** `doctor` never edits configs; agents never run `tofu apply`, `git push`, or production deploys.
3. **No external telemetry or remote pack registries:** Telemetry is strictly local metadata JSONL; all packs live in `~/.config/ai-workflow/packs/`.
4. **No re-enabling Gentle-AI prompt injection:** Preserves `token-budget-reform` (`installed_agents: []`) while keeping Gentle-AI RDD state intact.

---

## 8. Adversarial Self-Check (Fase 6)

Audited the complete plan (`00-baseline.md`, `docs/adr/0002..0006`, `specs/001..013`, `roles-matrix.md`, `traceability.md`, `open-questions.md`) against `SOURCE-PROMPT.md` §1, §5, §6, and §9:

1. **Coverage check (`46` IDs):** Found and fixed an arithmetic label error in `traceability.md` (header initially said `53` instead of the exact sum `9 + 6 + 10 + 13 + 4 + 4 = 46`). Confirmed **0** uncovered `CONFIRMED`/`PARTIAL` IDs.
2. **Tier accuracy catch (`AGENTS.md` High-Risk Surfaces):** Specs `001`, `004`, `005`, and `013` are conceptually Tier 2 capabilities, **but** their final CLI-wiring slices touch `bin/ai-workflow` or `bin/project-bootstrap`, which are listed as High-Risk Surfaces in `~/.config/ai-workflow/AGENTS.md`. **Resolution:** When executing slices touching `bin/*` in this repo, treat those specific slices under **Tier 3** verification (cross-vendor Spec-Challenge + adversarial review).
3. **Acyclic dependency check:** Initially `006` (whole spec) and `008` had a mutual reference (`008` needed Stage 1 scan; `006` Stages 2–3 needed CI templates). **Resolution:** Split `006` cleanly in the DAG into `006A` (Stage 1, v2.6) → `008` (CI/Containers, v3.0) → `006B` (Stages 2–3, v3.0) — strictly acyclic.
4. **Unverified claims check:** Flagged `go-mutesting` fork fragmentation (`gremlins` noted as active alternative in `005`) and flagged Antigravity `PreToolUse` exact stdin JSON schema for live probe in `003:T1` before enabling `block` mode.
5. **Budget & read-only integrity check:** All 13 specs project `+0` bytes in global rules; `git status` confirms zero existing files modified.

### Recommended Next Gate (Cross-Vendor Spec-Challenge — Not Executed)

Before setting `Status: Approved` on v2.6 Tier 3 specs (`002`, `003`, `006`), we recommend running a read-only cross-vendor Spec-Challenge with Claude Code (strictly upon human authorization):

```bash
ai-delegate claude --prompt-id architect/spec-challenge \
  "Review docs/roadmap/ROADMAP.md, docs/adr/0002..0006, and specs/001..003,006 for blind spots, Tier misclassifications, or budget risks."
```

---

## 9. Post-v3.3 Roadmap (Specs 023–027 — Updated 2026-12-21)

Following completion of Specs `014`–`022` (smart bootstrap, cloud/K8s/mobile/ai-app packs, portability, serverless doctor, headless `agy` plan mode, automated review gates, and symmetric orchestrator), the agreed next sequence is:

| Spec | Focus | Core Scope |
| :--- | :--- | :--- |
| **Spec 023** | **Model Routing & Footprint Hygiene** | Deterministic `policies/model-routing.json` (`Hydrogen` / `Carbon` / `Neon` / `Orchestrator` / `Sonnet 5.5` / `Opus 5.5`), retiring `Argon`/`3.8 Flash` references, `ai-delegate` + `review_runner.py` model resolution, enabled-plugin-aware duplicate MCP (`context7`) & skill footprint checks in `doctor.py` + `verify_budgets.py`. |
| **Spec 024** | **Codebase Memory Migration & Code Intelligence** | Upgrade `codebase-memory-mcp` (`>= 0.10.0` in `~/.local/bin/`, fixing CVEs + worktree isolation), symmetric Claude/Antigravity MCP setup, full `codegraph` removal, `rules/codebase-memory-compact.md`, `sdlc-code-intelligence` skill, prompt/verifier read-only graph integration, and headless `detect_changes` blast-radius context in `review_runner.py`. |
| **Spec 025** | **Engram Auto Mode Memory Adapter** | `ai-workflow memory save` CLI adapter (Claude auto mode refuses `mem_save` because the `engram@engram` hook rewrites its input) + `review_gate.py` recognition + rule-block fallback line. Split from the original Spec 025 on `2026-12-20`. |
| **Spec 026** ✅ | **Mechanical Anti-Hallucination** *(formerly Phase 3 / Spec 024)* — done, see [`specs/026`](../../specs/026-mechanical-anti-hallucination/spec.md) | `ai-workflow spec lint` (`0` LLM tokens before Spec-Challenge), `--run-verify` in `review_runner.py` (runner-captured verification evidence), strict `--json-schema` for review verdicts and per-`S#` coverage, and CLI-validated phase transitions. |
| **Spec 027** ✅ | **Third-Party Framework Resilience** *(split from Spec 025)* — done, see [`specs/027`](../../specs/027-third-party-framework-resilience/spec.md) | `policies/ownership.json`, `policies/tool-contracts.json`, `ai-workflow compat [--live]`, `TOOL-COMPAT` / `OWNERSHIP` checks in `doctor.py`, and the [upgrade playbook](../playbooks/third-party-upgrades.md) (`gentle-ai`, `engram`, `codebase-memory-mcp`, `claude`, `agy`). |

> **Renumbering note:** In [ADR 0008](../adr/0008-symmetric-orchestrator-and-autonomous-gates.md) and `specs/022-symmetric-orchestrator-and-gates/spec.md`, **Phase 3 — Mechanical Anti-Hallucination** was originally numbered **Spec 024**. It is shifted to **Spec 026** so **Codebase Memory Migration** (`024`) and **Engram Auto Mode & Third-Party Framework Resilience** (`025`) land immediately after **Spec 023**. On `2026-12-20` that Spec 025 was split: **Engram Auto Mode Memory Adapter** stays `025`, and **Third-Party Framework Resilience** becomes `027`.
