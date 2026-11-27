# Baseline Verification Report (`00-baseline.md`)

- **Date:** `2026-11-27`
- **Repository:** `~/.config/ai-workflow/` (branch `feat/workflow-v2-bootstrap`, HEAD `65e64d8`, declared version **AI-Workflow v2.5**)
- **Mode:** Planning / Read-Only Verification (zero existing files modified)
- **Language Convention:** Existing ADRs (`docs/adr/0001-*.md`) and specs (`specs/*/spec.md`) are written in **English**; all new roadmap/spec/ADR planning artifacts follow this convention.

---

## 1. Repository & Environment Inventory

### 1.1 Structure & Recent Git History

Top-level layout of `~/.config/ai-workflow/` (clean working tree prior to creating `docs/roadmap/`):
- `GLOBAL_RULES.md`, `AGENTS.md`, `CLAUDE.md`, `GLOSSARY.md`
- `rules/`: `GEMINI.md`, `claude-workflow-block.md`, `persona-compact.md`, `engram-compact.md`
- `bin/`: `ai-workflow` (724 L / 25,669 B), `ai-delegate` (442 L / 15,200 B), `project-bootstrap` (44 L / 1,379 B)
- `plugins/sdlc-studio/`: `plugin.json`, `agents/adversarial-verifier.md`, `skills/` (6 skills)
- `prompts/`: `README.md` + 7 versioned prompts (`architect/{adr-draft,spec-challenge}`, `builder/{hotfix-tier1,tdd-slice}`, `qa/browser-e2e`, `reviewer/{adversarial-diff-review,security-audit}`)
- `templates/`: `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `GLOSSARY.md`, `docs/adr/`, `specs/_template/`
- `scripts/restore-backup.sh`
- `docs/adr/`: `0001-workflow-v2-asymmetric-multi-agent-sdlc.md` (`Accepted`)
- `specs/`: `workflow-v2-bootstrap/` (`Approved`), `token-budget-reform/` (`Approved`, completed `65e64d8`)
- `tests/`: `run_all.sh`, `test_t0_rdd_env.sh`..`test_t4_skills.sh`, `validate_schemas.py`, `verify_budgets.py`

Recent commits (`git log --oneline -8`):
- `65e64d8` `chore(env): harden budget canaries and close token-budget-reform handoff`
- `3e5561d` `feat(sync): manage compact persona and engram rules with total budget guards`
- `d6754db` `feat(rules): absorb compact ODD principles and add compact persona/engram rules`
- `c258fa6` `feat(t5): finalize v2.5 global rules, budget checks, and master test suite`
- `76d794f`..`4ba4364` `sdlc-studio` plugin & 6 skills
- `2788d0f` `feat(t3): upgrade project bootstrap templates to AI-Workflow v2.5`
- `4c698c8` `feat(t2): add symmetric ai-delegate bridge with JSON session capture and worktrees`
- `0d74f07` `feat(t1): add versioned prompts library, prompts CLI, and atomic sync-links`

### 1.2 Rule Budgets & Remaining Headroom

Verified via `wc -l -c` and `python3 tests/verify_budgets.py`:

| File | Lines | Max Lines | Margin (Lines) | Bytes | Max Bytes | Margin (Bytes) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `GLOBAL_RULES.md` | 37 | 200 | +163 | 3,411 | 24,000 | +20,589 |
| `rules/GEMINI.md` (`~/.gemini/GEMINI.md`) | 17 | 200 | +183 | 1,806 | 24,000 | +22,194 |
| `rules/claude-workflow-block.md` | 19 | 200 | +181 | 1,827 | 24,000 | +22,173 |
| `rules/persona-compact.md` | 8 | 35 | +27 | 1,116 | 1,800 | +684 |
| `rules/engram-compact.md` | 22 | 55 | +33 | 1,744 | 3,000 | +1,256 |
| **Antigravity Total Global Rules** | — | — | — | **4,666** | **10,000** | **+5,334** |
| **Claude `~/.claude/CLAUDE.md` Total** | **55** | **150** | **+95** | **4,823** | **10,000** | **+5,177** |

> **Important constraint discovered (`verify_budgets.py:16-17`):** Post-`token-budget-reform`, there is an additional total global budget cap of **`<= 10,000` bytes** per agent (and `<= 150` total lines for `~/.claude/CLAUDE.md`). All v2.6–v3.x specs must preserve `+0` lines in global rules unless strictly justified.

### 1.3 Component Inventory (Skills, Prompts, CLIs, Templates)

- **Skills (`plugins/sdlc-studio/skills/`):** 6 skills totaling 130 lines / 9,732 bytes (each 17–24 lines; zero `>= 50`-char prose duplication vs `GLOBAL_RULES.md`).
- **Prompts (`prompts/*/*.md`):** 7 prompts totaling 170 lines / 6,756 bytes (each 22–28 lines; cap `max_lines: 60`).
- **CLIs (`bin/`):** `ai-workflow` (724 L), `ai-delegate` (442 L), `project-bootstrap` (44 L).
- **Templates (`templates/`):** `AGENTS.md` (46 L), `CLAUDE.md` (8 L), `GEMINI.md` (11 L), `GLOSSARY.md` (18 L), `docs/adr/`, `specs/_template/`.

### 1.4 Automated Test Suite (`bash tests/run_all.sh`)

Verified read-only/isolated (`mktemp` sandboxes for all mutating tests):
- **Syntax checks:** PASS (`ai-workflow`, `ai-delegate`, `project-bootstrap`, `restore-backup.sh`)
- **T0 (`test_t0_rdd_env.sh`):** 7 passed, 0 failed
- **T1 (`test_t1_prompts.sh`):** 19 passed, 0 failed
- **T2 (`test_t2_ai_delegate.sh`):** 18 passed, 0 failed
- **T3 (`test_t3_templates.sh`):** 5 passed, 0 failed
- **T4 (`test_t4_skills.sh`):** 6 passed, 0 failed
- **Schemas (`validate_schemas.py`):** PASS (7 prompts + 6 skills + `plugin.json` + zero duplication)
- **T5 (`verify_budgets.py`):** PASS (all budgets, markers, legacy-string checks, and exact block match)
- **Total:** **55/55 tests PASS**.

### 1.5 Context Footprint & Local Tooling

- **Antigravity:**
  - Skills discovered on disk: **105** skill directories (across `~/.gemini/config/skills/` and 11 plugins in `~/.gemini/config/plugins/`: `agent-skills`, `context7`, `data-agent-kit-plugin`, `gcalendar`, `gdocs`, `gdrive`, `gemini-api`, `gentle-ai-engram`, `gsheets`, `netlify`, `sdlc-studio`). Zero exact-name collisions, zero broken symlinks; **semantic overlaps exist** (e.g., `code-review-and-quality` vs `sdlc-security-and-adversarial-review`, `spec-driven-development` vs `sdlc-intake-and-spec`, `browser-testing-with-devtools` vs `sdlc-qa-and-browser`, `security-and-hardening` vs `sdlc-security-and-adversarial-review`).
  - MCP servers: `codebase-memory`, `context7` in `~/.gemini/config/mcp_config.json`, plus plugin-provided `context7_context7` and `gentle-ai-engram_engram` (4 total).
  - **Native Hooks Confirmed:** `/home/fede/.gemini/antigravity/builtin/skills/agy-customizations/docs/hooks.md` confirms Antigravity supports `hooks.json` with `SessionStart`, `PreToolUse`, `PostToolUse`, `PreInvocation`, `PostInvocation`, and `Stop` events.
- **Claude Code:**
  - Skills in `~/.claude/skills/`: **17** entries (including 6 `sdlc-*` symlinks + Gentle-AI skills).
  - MCP servers: `codegraph`, `context7`, `engram` in `~/.claude.json` **plus** `engram@engram: true` in `~/.claude/settings.json` (duplicate Engram registration).
  - Hooks in `~/.claude/settings.json`: only Orca terminal hook in `PreToolUse` (no `ai-workflow` enforcement hooks yet).
  - `permissions.deny`: 23 entries blocking `rm -rf`, `scp`, `.env`, `~/.ssh/**`, `~/.aws/credentials`, `*.pem`, `*.key`, `**/secrets/*`.
- **Installed CLIs on host:** `bash`, `python3`, `jq`, `git`, `docker`, `make`, `claude`, `agy`, `gentle-ai` (`4.5.0`).
- **Absent CLIs on host (must be installed or containerized when adopted):** `just`, `mise`, `gitleaks`, `semgrep`, `trivy`, `osv-scanner`, `syft`, `cosign`, `tofu`, `terraform`, `pulumi`, `lefthook`, `pre-commit`, `k6`, `checkov`, `infracost`.
- **GitLab CI reuse check:** `find ~ -maxdepth 3 -name '.gitlab-ci.yml'` returned empty; no local GitLab CI templates found to reuse.

---

## 2. Verification of Global Audit Pending Items (`P-01`..`P-09`)

| ID | Status | Evidence | Roadmap Action |
| :--- | :--- | :--- | :--- |
| **P-01** | `ALREADY-DONE` (for `mcp_config.json`) / `PARTIAL` (other files) | `~/.gemini/config/mcp_config.json` contains only `codebase-memory` (`NODE_ENV`) and `context7` — `FIGMA_API_KEY` is absent. However, a literal `API_KEY` (len=13) was detected in `~/.gemini/config/projects/cc2f36fa-8645-4f83-91ab-bf8e107dc0d0.json` (value not printed). | **Phase 0 (Hygiene):** inspect & clean that project JSON key if secret; automate via `D-03` (`doctor --global`). |
| **P-02** | `ALREADY-DONE` | `~/.claude/settings.json` shows `mattpocock-skills@claude-plugins-official: false` and `superpowers@anthropic-plugin-directory: false`. | None (guard against regression in `A-05` `doctor`). |
| **P-03** | `CONFIRMED` | `~/.claude.json` registers `mcpServers.engram` AND `~/.claude/settings.json` enables `engram@engram: true`. | **Phase 0 (Hygiene):** remove duplicate Engram registration in Claude Code (human-approved edit to `~/.claude.json` or `settings.json`). |
| **P-04** | `ALREADY-DONE` | `~/.gemini/config/plugins/gentle-ai-engram` is installed and active in Antigravity (`gentle-ai-engram_engram` MCP). | None (verify in `A-05` `doctor`). |
| **P-05** | `ALREADY-DONE` | `git config --global --list` confirms `init.defaultbranch=main` and `core.excludesfile=/home/fede/.config/git/ignore` (101 B, exists). | None (verify in `A-05` `doctor`). |
| **P-06** | `PARTIAL` | Zero broken symlinks in `~/.gemini` and zero exact-name duplicates. However, Antigravity loads **105** skills including `agent-skills` plugin with semantic overlaps (`spec-driven-development` vs `sdlc-intake-and-spec`, `code-review-and-quality` vs `sdlc-security-and-adversarial-review`, `security-and-hardening` vs `sdlc-security-and-adversarial-review`, `browser-testing-with-devtools` vs `sdlc-qa-and-browser`). | **Phase 0 (Hygiene) + `E-03`:** audit redundant plugins/skills in Antigravity and enforce context footprint budget in `doctor`. |
| **P-07** | `NOT-APPLICABLE` | Explicitly superseded by `docs/adr/0001-workflow-v2-asymmetric-multi-agent-sdlc.md` (Full-SDLC capabilities for both agents) and `specs/token-budget-reform/spec.md` (`installed_agents: []` decouples Gentle-AI prompt injection). | None. |
| **P-08** | `PARTIAL` | The `Status: Approved` gate exists in prose (`GLOBAL_RULES.md:20-21`, `rules/claude-workflow-block.md`, `sdlc-intake-and-spec/SKILL.md:23`), NOT as a mechanical `PreToolUse` hook in `~/.claude/settings.json` or `~/.gemini/config/hooks.json`. | Covered by **`A-04`** (mechanical enforcement hooks in v2.6). |
| **P-09** | `ALREADY-DONE` / `PARTIAL` | `~/.gentle-ai/state.json` has `installed_agents: []` (so `pi` is not managed). Running `gentle-ai sync --dry-run` blocked on interactive update prompt `4.5.0 -> 5.1.0`; `gentle-ai` binary upgrade is optional and human-owned. | **Phase 0 (Hygiene):** human decides whether to upgrade `gentle-ai` binary `4.5.0 -> 5.1.0` (keeping `installed_agents: []`). |

---

## 3. Verification of Improvement Catalog (`A-01`..`E-04`)

### A. Workflow Architecture

| ID | Status | Evidence | Assigned Spec |
| :--- | :--- | :--- | :--- |
| **A-01** | `CONFIRMED` | `bin/project-bootstrap:1-44` copies static templates blindly; no greenfield/in-progress/legacy detection, no reverse-spec or health-audit flow. | `004-brownfield-entry-modes` |
| **A-02** | `CONFIRMED` | No pack/profile manifest (`.ai-workflow.yml`) or optional pack system exists in repo; `templates/` is monolithic. | `007-packs-and-profiles` |
| **A-03** | `CONFIRMED` | `templates/AGENTS.md:9-14` has free-form `<command>` placeholders; no standard verb contract (`setup`, `lint`, `fmt`, `test`, `test:diff`, `build`, `scan`, `e2e`, `release`, `doctor`) or task runner. | `001-command-contract-and-spec-nfr` |
| **A-04** | `CONFIRMED` | `GLOBAL_RULES.md:20-37` rules (`<= 400` lines, Conventional Commits, no `--yolo`, no push, `Status: Approved`) are prose-only; `~/.claude/settings.json` has only Orca hook; no `~/.gemini/config/hooks.json` or pre-commit config. | `003-mechanical-enforcement-and-hooks` |
| **A-05** | `CONFIRMED` | `bin/ai-workflow:39-49` exposes `init`, `new-spec`, `status`, `prompts`, `sync-links` — no `doctor` command (`--global` or `--project`). | `002-doctor-and-agent-secret-hygiene` |
| **A-06** | `CONFIRMED` | No version marker in bootstrapped projects, no `ai-workflow upgrade`, no `CHANGELOG.md` in `~/.config/ai-workflow/`. | `007-packs-and-profiles` |

### B. Roles

| ID | Status | Evidence | Assigned Spec |
| :--- | :--- | :--- | :--- |
| **B-01** | `CONFIRMED` | `prompts/` has `architect/`, `builder/`, `qa/`, `reviewer/` — no `product/` role, brief template, or prioritization framework. | `009-expanded-sdlc-roles` |
| **B-02** | `CONFIRMED` | `prompts/architect/` has only `adr-draft.md` and `spec-challenge.md`; no STRIDE threat model, C4 templates, or architecture fitness functions. | `005-testing-threat-modeling-and-evals` |
| **B-03** | `PARTIAL` | `sdlc-qa-and-browser/SKILL.md:14` mentions spot-checking labels/focus/contrast, but has no WCAG 2.2 AA standard, no `axe-core` integration, and no Figma-to-component workflow. | `009-expanded-sdlc-roles` |
| **B-04** | `CONFIRMED` | Testing limited to TDD (`sdlc-tdd-builder`) + E2E (`sdlc-qa-and-browser`); see `C-04`. | `005-testing-threat-modeling-and-evals` |
| **B-05** | `CONFIRMED` | No Platform/DevOps role, skill, or prompt in `plugins/sdlc-studio/` or `prompts/`. | `008-devops-ci-containers-and-dev-env` |
| **B-06** | `PARTIAL` | `sdlc-release-and-observability/SKILL.md:10-15` covers pre-release & rollback only; no SLIs/SLOs, runbooks, or postmortem templates. | `011-observability-sre-and-performance` |
| **B-07** | `PARTIAL` | DB migrations listed in `templates/AGENTS.md:21` and `expand-and-contract` mentioned in `sdlc-release-and-observability:13`; no DBA role, migration template, backup-restore test, or PII policy. | `012-api-data-docs-and-lifecycle` |
| **B-08** | `CONFIRMED` | No Tech Writer role, Diátaxis structure, or docs DoD check. | `012-api-data-docs-and-lifecycle` |
| **B-09** | `CONFIRMED` | No Release Manager role, automated SemVer, or CHANGELOG generation. | `008-devops-ci-containers-and-dev-env` |
| **B-10** | `PARTIAL` | `reviewer/security-audit.md` covers manual read-only AppSec review; no automated DevSecOps scanner ingestion or agent-security audit. | `006-devsecops-pipeline-and-supply-chain` |

### C. SDLC Phases

| ID | Status | Evidence | Assigned Spec |
| :--- | :--- | :--- | :--- |
| **C-01** | `CONFIRMED` | `templates/specs/_template/` has only generic spec/tasks/handoff; no mandatory NFR section and no brownfield templates (refactor, audit, migration, incident/hotfix, deprecation). | `001-command-contract-and-spec-nfr` |
| **C-02** | `CONFIRMED` | No devcontainer, `mise`, `.editorconfig`, per-language linter templates, or agent sandbox policy. | `008-devops-ci-containers-and-dev-env` |
| **C-03** | `CONFIRMED` | No anti-slopsquatting verification step, lockfile/Renovate template, or license policy. | `006-devsecops-pipeline-and-supply-chain` |
| **C-04** | `CONFIRMED` | No diff-scoped mutation testing, property-based testing, contract testing, diff-coverage gate, or flaky-test quarantine policy. | `005-testing-threat-modeling-and-evals` |
| **C-05** | `CONFIRMED` | No gitleaks/Semgrep/OSV/Trivy/Syft/cosign/ZAP templates, severity policy, or expiring-exceptions format. | `006-devsecops-pipeline-and-supply-chain` |
| **C-06** | `CONFIRMED` | No GitHub Actions or GitLab CI templates, immutable artifact promotion, SemVer automation, or preview-deploy workflow. | `008-devops-ci-containers-and-dev-env` |
| **C-07** | `CONFIRMED` | No hardened multi-stage Dockerfile templates (digest-pinned, non-root, `HEALTHCHECK`, `.dockerignore`, Trivy scan, OCI labels). | `008-devops-ci-containers-and-dev-env` |
| **C-08** | `CONFIRMED` | No `infra` pack, IaC tooling standard, plan-only agent boundary, policy-as-code (Checkov/OPA), FinOps (Infracost), or cloud checklist. | `010-cloud-iac-and-finops` |
| **C-09** | `CONFIRMED` | No OpenTelemetry starter, `/healthz`+`/readyz` contract, SLI/SLO spec section, runbook/postmortem templates, or incident workflow. | `011-observability-sre-and-performance` |
| **C-10** | `CONFIRMED` | No performance budgets, k6/Lighthouse CI templates, N+1 review checklist, or profiling guides. | `011-observability-sre-and-performance` |
| **C-11** | `CONFIRMED` | No OpenAPI/AsyncAPI breaking-change check (`oasdiff`), zero-downtime migration template, backup-restore cadence, or PII retention policy. | `012-api-data-docs-and-lifecycle` |
| **C-12** | `CONFIRMED` | No Diátaxis documentation structure, standard README template, or docs-updated DoD check. | `012-api-data-docs-and-lifecycle` |
| **C-13** | `CONFIRMED` | Lifecycle stops at release; no maintenance cadence, deprecation policy, or decommission checklist. | `012-api-data-docs-and-lifecycle` |

### D. AI Agent Security

| ID | Status | Evidence | Assigned Spec |
| :--- | :--- | :--- | :--- |
| **D-01** | `CONFIRMED` | No MCP allowlist, version pinning, or inventory check across `~/.gemini/config/mcp_config.json` and `~/.claude.json`. | `009-expanded-sdlc-roles` (with `002` doctor check) |
| **D-02** | `PARTIAL` | `GLOBAL_RULES.md:36` and `reviewer/security-audit.md:23` mention treating external data as untrusted, but `sdlc-qa-and-browser`, `ai-delegate`, and future web/issue-reading skills lack explicit data-vs-instruction isolation rules. | `009-expanded-sdlc-roles` |
| **D-03** | `CONFIRMED` | No gitleaks scan in `doctor --global`, no secret-pattern regression test in `tests/`, and P-01 found a literal `API_KEY` in a Gemini project JSON file. | `002-doctor-and-agent-secret-hygiene` |
| **D-04** | `PARTIAL` | `ai-delegate` enforces `plan` vs `acceptEdits` by prompt prefix (`reviewer/*`, `architect/*` vs `builder/*`, `qa/*`), and `adversarial-verifier` is read-only; no formal role-permission matrix covering network/commands/sandbox. | `009-expanded-sdlc-roles` |

### E. Meta: Workflow Measurement & Verification

| ID | Status | Evidence | Assigned Spec |
| :--- | :--- | :--- | :--- |
| **E-01** | `CONFIRMED` | `sdlc-release-and-observability:16-22` tracks `rdd_findings_count`, `test_failures_before_green`, `fixup_diff_lines` manually, but there are zero golden-set eval fixtures for any of the 7 prompts. | `005-testing-threat-modeling-and-evals` |
| **E-02** | `CONFIRMED` | No local per-task telemetry log (tier, models, iterations, verifier findings, escaped defects) or DORA metrics template. | `013-workflow-telemetry-and-context-guard` |
| **E-03** | `CONFIRMED` | `verify_budgets.py` checks global rule file sizes (`<= 10 KB`) but does NOT budget or report total loaded skills (currently 105 in Antigravity!) or MCP server counts per agent. | `013-workflow-telemetry-and-context-guard` (integrated into `002` `doctor`) |
| **E-04** | `PARTIAL` | `tests/run_all.sh` passes 55/55 checks for v2.5, but has no tests for packs, `doctor`, hooks, upgrade idempotency, or secret-pattern guards. | Cross-cutting requirement in **every spec** (`001`..`013`) |

---

## 4. Key Divergences from Source Prompt (Implications for Planning)

1. **`token-budget-reform` (2026-11-27) already reshaped the environment:**
   - Gentle-AI prompt injection is **decoupled** (`installed_agents: []`), and `ai-workflow` is already the sole global rules source (including `rules/persona-compact.md` and `rules/engram-compact.md`).
   - Total global rules budget is now **`<= 10,000` bytes** per agent (tighter than the 24 KB per-file cap cited in the prompt).
   - **6 of 9 audit pending items** (`P-02`, `P-04`, `P-05`, `P-07`, and most of `P-01`/`P-09`) are already resolved or superseded; only `P-03` (duplicate Engram in Claude Code), the leftover `API_KEY` in one Gemini project JSON (`P-01`), Antigravity's 105-skill footprint (`P-06`), and mechanical `Status: Approved` hook (`P-08`) remain.
2. **Antigravity DOES support native lifecycle hooks (`hooks.json`):**
   - Verified in `/home/fede/.gemini/antigravity/builtin/skills/agy-customizations/docs/hooks.md`: `PreToolUse`, `PostToolUse`, `SessionStart`, `PreInvocation`, `PostInvocation`, `Stop`.
   - This eliminates the assumed asymmetry for `A-04`! Both Claude Code (`settings.json`) and Antigravity (`hooks.json`) can invoke the **same shared enforcement scripts** in `~/.config/ai-workflow/hooks/`.
3. **DevSecOps / IaC CLIs are not yet installed locally:**
   - Only `docker` and `make` are present on this machine; `just`, `mise`, `gitleaks`, `semgrep`, `trivy`, `osv-scanner`, `syft`, `cosign`, `tofu`, `lefthook`, `k6`, `checkov`, `infracost` are absent.
   - Planning should design **graceful degradation + optional containerized execution (`docker run`)** so local checks work without forcing 15 global host installs.
