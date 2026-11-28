# Changelog

All notable changes to `ai-workflow` are documented in this file following [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning](https://semver.org/).

## [3.1.0] - 2026-11-28
### Added
- **Cloud IaC & FinOps (`specs/010`):** Opt-in `packs/infra` (local-first OpenTofu, Checkov, OPA v1 Rego, `sdlc-cloud-iac` skill, OIDC drift & Infracost CI), `prompts/reviewer/cloud-iac-audit.md`, `helm/**` high-risk surface, and hardened whole-command plan-only IaC boundary in `hooks/pre-tool-guard.py`.
- **Observability, SRE & Performance (`specs/011`):** Pack-scoped SLI/SLO, runbook, incident, blameless postmortem, `/healthz`+`/readyz` contract, 4 language OTel OTLP starters, `k6` & `Lighthouse CI` templates, and `prompts/reviewer/perf-sre-review.md`.
- **API, Data, Docs & Lifecycle (`specs/012`):** SHA-pinned `oasdiff` breaking-change CI, API versioning/`Sunset` policy, expand-and-contract DB migration/backup/PII templates, Diátaxis docs skeleton, `templates/README.md`, maintenance/decommission checklists, `prompts/reviewer/data-migration-review.md`, and `adversarial-diff-review@v2` (`Documentation DoD`).
- **Telemetry & Context Footprint Guard (`specs/013`):** Schema-validated `policies/context-budgets.json`, dual-agent `doctor` `P-06` guard (excluding uninstalled Claude marketplaces), local-only locked 180-day telemetry (`bin/lib/telemetry.py`), `ai-workflow metrics` DORA CLI (`bin/lib/metrics.py`), and `S13.4` zero-side-effect snapshot in `tests/run_all.sh`.

## [3.0.0] - 2026-11-27
### Added
- Canonical `VERSION` file (`3.0.0`) and modular pack architecture (`packs/*/pack.json`, zero-collision namespaced exports, portable pack-scoped skill copies).
- Wave 1 packs (`core`, `lang-python`, `lang-ts`, `api`, `web`) and Wave 2 pack skeletons (`lang-go`, `mobile`, `lang-java`, `data`, `ai-app`).
- Deterministic stack auto-detection (`bin/lib/detect_packs.py`), `--packs` / `--task-runner` / `--ci-provider` flags, and `.ai-workflow.yml` manifest in `bin/project-bootstrap`.
- Non-destructive `ai-workflow upgrade [path] [--dry-run] [--packs <csv>]` with SHA-256 `[MANUAL-MERGE]` preservation, symlink boundary checks, and downgrade refusal.

## [2.7.0] - 2026-11-27
### Added
- Brownfield entry-mode detection (`bin/lib/detect_mode.py`), zero-write `--dry-run`, `--force` backup, symlink/path-escape guards, and unified `ai-workflow init`.
- `prompts/architect/reverse-spec.md`, `prompts/reviewer/health-audit.md`, `prompts/architect/threat-model-stride.md`, and optional mode/architect templates.
- `sdlc-testing-strategy` skill (`<= 40` lines, registered in `plugin.json` `v2.7.0`), golden-set prompt evals (`evals/prompts/`), `ai-workflow prompts eval`, and 2-strike regression indicators in `prompts review`.

## [2.6.0] - 2026-11-27
### Added
- 10-verb Command Contract (`justfile` + `Makefile`), NFRs + `Surfaces:` spec contract, and 5 brownfield spec variants (`ai-workflow new-spec --type`).
- `ai-workflow doctor` (`--global`/`--project`/`--json`) and redacted secret scanner (`bin/lib/secret_scan.py`).
- Dual-agent `PreToolUse` mechanical guard (`hooks/pre-tool-guard.py`), `hooks/commit-guard.sh`, `hooks/ci-spec-gate.py`, and Stage 1 DevSecOps SARIF severity gate.

## [2.5.0] - 2026-11-25
### Added
- Asymmetric multi-agent SDLC foundation (`GLOBAL_RULES.md`, `ai-workflow`, `ai-delegate`, `sdlc-studio` plugin, versioned prompt library, token-budget-reform).
