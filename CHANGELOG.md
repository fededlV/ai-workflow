# Changelog

All notable changes to `ai-workflow` are documented in this file following [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning](https://semver.org/).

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
