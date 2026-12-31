# Changelog

All notable changes to `ai-workflow` are documented in this file following [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning](https://semver.org/).

## [Unreleased]
### Added
- **Specialized agents (`specs/032`):**
  - `ai-workflow review audit` runs up to two specialists before the general auditor, selected by path from `policies/review-specialists.json`, and merges the results. Receipts record each part and its reviewer.
  - Findings state their `certainty`. Blocking findings marked `unsure` go to `reviewer/finding-adjudication` at `high` effort; if that call fails, they stand (`REVIEW_ADJUDICATION_FAILED`).
  - Optional spec header lines `Review Specialists` and `Review Effort: high`, checked by `spec lint` (`SL15`).
  - `sdlc-software-design` skill, and an optional `Skills` line in tasks that builders load before they write code.
  - ADR 0014 records the replay of past audits. Tier 3 general audits stay at `high` effort.
- **Flexible reviewer (`specs/031`):**
  - `ai-workflow review challenge|audit --reviewer auto`, now the default, prefers the vendor that is not the author and switches to the author's vendor when the first has no quota. A named reviewer is never replaced.
  - `spec phase` accepts same-vendor receipts with a `NOTE:` line. A Tier 3 audit by the author's vendor needs `ai-workflow review confirm <slug> --force-same-vendor`, which the tool guard leaves to the human.
  - `ai-delegate` exits `6` when the agent has no quota left. `bin/lib/quota.py` reads the remaining Gemini quota without tokens.
  - `prompt_routes` in `policies/model-routing.json`: Spec-Challenges use `Gemini 4 Neon` `high` or `Sonnet 5.6` `high`. Tier 2 audits use `medium` effort.
  - Telemetry records effort and token counts per run, and `ai-workflow metrics` adds them up by agent, model, effort and prompt.
- **Third-party framework resilience (`specs/027`):**
  - `policies/tool-contracts.json` records the minimum and last tested version of `claude`, `agy`, `engram`, `gentle-ai` and `codebase-memory-mcp`, and the flags and output we rely on. `policies/ownership.json` records who owns each shared path in `$HOME` and which vendor files we edited on purpose.
  - `ai-workflow compat [--tool <name>] [--live] [--json]` checks the installed tools in a throwaway `HOME`, without tokens. `--live` adds one model call per agent. Exit codes: `0` pass, `1` fail, `2` usage or policy error, `3` warnings only.
  - `doctor --global` reports `TOOL-COMPAT` (version drift) and `OWNERSHIP` (replaced links, changed vendor files), only as `PASS` or `WARN`.
  - `docs/playbooks/third-party-upgrades.md`: how to back up, upgrade, check and roll back each tool.
- **Mechanical anti-hallucination (`specs/026`):**
  - `ai-workflow spec lint <slug> [--json]` checks headers, sections, `Given/When/Then`, IDs, task coverage and handoff fields (`SL01`–`SL14`). `review challenge` and `review audit` exit `8` without calling a reviewer while it fails.
  - `ai-workflow review audit --run-verify` runs the verification commands of `AGENTS.md` at the Baseline Commit, after the tool guard allows them, and sends their output to the reviewer. A failing command exits `8`, a changed tree exits `2`, and receipts record the evidence source. `AI_WORKFLOW_VERIFY_TIMEOUT` limits each command.
  - `ai-workflow spec phase <slug> <Phase>` moves `Current Phase` only when lint, approval, tasks and receipts allow it.
  - `ai-delegate --json-schema <file>` requires structured output and exits `7` (`SCHEMA_MISSING`, `INVALID_JSON`) without it.
- **Engram auto-mode memory adapter (`specs/025`):**
  - `ai-workflow memory save --topic <key> --title <title> [--type <type>] [--project <name>] [--cwd <dir>]` saves stdin to Engram when Claude Code auto mode refuses `mem_save` (the `engram@engram` hook rewrites its input). Strict exit codes: `0` saved, `2` invalid input, `3` secret refused, `4` engram failure, `5` disabled.
  - The `Stop` gate counts the adapter as a save, its reminder names it as the single fallback, and the Claude rule block gains one line for it.
- **Codebase Memory MCP migration & code intelligence (`specs/024`):**
  - Replaced legacy graph tooling with `codebase-memory-mcp >= 0.12.1` across rules (`rules/codebase-memory-compact.md`), MCP allowlist (`policies/mcp-allowlist.json`), `sync-links`, and `verify_budgets.py`.
  - Added 9th SDLC skill `sdlc-code-intelligence`, mechanical 10-read-only / 4-mutating tool separation in `adversarial-verifier.md`, and read-only graph-aware prompts (`adversarial-diff-review@v4`, `reverse-spec@v2`, `health-audit@v2`).
  - Added fail-open `detect_changes` blast-radius artifact capture (`audit-r<N>.impact`) in `review_runner.py`, read-only `CODEGRAPH-RETIRED` / `CBM-HEALTH` diagnostics in `doctor.py`, and rollback-safe `ai-workflow migrate-codebase-memory`.
- **Model routing policy & footprint hygiene (`specs/023`):**
  - Added schema-validated `policies/model-routing.json` and automatic `--tier` model/effort resolution (with Gemini effort-suffix mapping and pre-worktree retired-model fail-fast) in `bin/ai-delegate`.
  - Added `validate_no_retired_models()` regression gate in `tests/validate_schemas.py` and skill size caps plus active MCP/skill footprint checks (`--strict-footprint`) in `tests/verify_budgets.py` and `policies/context-budgets.json`.
  - Updated `bin/lib/doctor.py` (`P-03`, `P-03-STALE`, `P-06`) to respect `~/.gemini/config/config.json` disabled plugins and scan both `.mcp.json` and `mcp_config.json`.
- **Symmetric orchestration and gates (`specs/022`):**
  - The `Stop` review gate also runs in Antigravity (`--with-hooks`). In both agents it continues an approved build task by task, and asks for fixes after `NOT_READY` or `FAIL`. Only the session that owns the spec is asked. A turn ends when nothing changed, after 8 continuations, or after 3 failed rounds.
  - `ai-workflow review challenge|audit --reviewer <gemini|agy|claude>`. Without the flag, the reviewer comes from `AI_WORKFLOW_REVIEWER`, the new `Author Agent` line in `handoff.md`, or `AI_WORKFLOW_HOST_AGENT`, and defaults to Gemini. Receipts record the reviewer.
  - `sdlc-orchestrator` skill for approved Tier 2/3 specs. Inline Default now covers Tier 1 only.
  - The tool guard asks before `sync-links --with-hooks`, `install.sh --with-hooks`, `sync_hooks.py`, and forced review rounds.
- **Automated cross-vendor reviews and Engram saves (`specs/021`):**
  - `ai-workflow review challenge|audit|status` runs Gemini's Spec-Challenge and adversarial audit, with secret scanning, content-bound receipts, and a limit of 3 consecutive failed rounds.
  - A Claude Code `Stop` hook (`--with-hooks`) asks for the review that is due on specs with `Review Gate: auto`, which `new-spec` now adds together with `Baseline Commit`.
  - Review verdicts and completed specs are saved to the repository's Engram project. `AI_WORKFLOW_REVIEW_GATE=off` and `AI_WORKFLOW_ENGRAM=off` disable each part.
  - `ai-delegate --allow-read` lets `gemini` in `plan` mode read exact files in `<git-common-dir>/ai-workflow/`.

### Fixed
- **Multi-line commands in the tool guard (`specs/034`):**
  - `hooks/pre-tool-guard.py` has a second reader, which reads joined lines, comments, heredocs and unclosed quotes as the shell does. The first reader stays unchanged, and the stricter decision of the two wins, so no decision gets weaker. Gated commands get the same decision on one line and over several lines, after shell keywords, and behind `env -u`, `env -S`, `exec -a`, `sh -euc` and wrappers with a path.
  - The guard asks the human after an error, or after 3 s, instead of ending without a decision.
  - A review report has one `REVIEW_VERDICT:` line also when a reviewer writes the marker with more colons.
- **Gemini reviews that ended without a verdict (`specs/030`):** `agy` cancels a headless run when the reviewer requests something that is neither allowed nor denied. `ai-delegate` now denies MCP calls and everything in `.git` except the granted files, so such a request returns an error and the review continues. `--deny-read <path>` withholds one more file, and the runner uses it when there is no blast-radius file. `reviewer/adversarial-diff-review` is now `v6`, and `compat --live` fails when `agy` stops returning these denials.
- **Failed Engram saves counted as saved (`specs/028`):** the `Stop` gate treated any save attempt as a save, so a refused `mem_save` or a failed `ai-workflow memory save` silenced the reminder. A save now counts only when its result reports success, and the gate reminds when the last successful commit was issued after the last successful save.
- **False `CBM-HEALTH` warning (`specs/027`):** doctor reported a healthy `codebase-memory-mcp` as unhealthy while an agent session kept its daemon open. It now reads `config --help` instead of `config list`.
- **Engram saves with dash-leading text (`specs/025`):** `engram save` parsed a title or content starting with `-` as a flag; `engram_sync.py` now prefixes one space, which Engram trims on storage. Subprocess `OSError`s are also caught.
### Changed
- **Structured review verdicts (`specs/026`):** Reviews follow `policies/review-verdict-*.schema.json` instead of a final `REVIEW_VERDICT` line. Verdicts that contradict their findings or skip a criterion exit `7` (`REVIEW_VERDICT_INVALID`). `architect/spec-challenge` is now `v4` and `reviewer/adversarial-diff-review` is `v5`. `--evidence` is optional with `--run-verify`.
- **Retired `Argon` & `3.8 Flash` in active skills, prompt metadata, and glossary (`specs/023`):** Updated `sdlc-model-router/SKILL.md`, 16 `prompts/**/*.md` `model_targets` headers, and `GLOSSARY.md` to the verified `Gemini 4` (`Hydrogen`/`Carbon`/`Neon`/`Orchestrator`) and `Claude 5.5` (`Sonnet`/`Opus`) ladder.
- **`ai-delegate claude` in `plan` mode (`specs/022`):** Only `Read`, `Grep` and `Glob` are available, without MCP servers. Invalid JSON, a Claude error, a denied read or an empty result exits `7`.
- `ai-workflow review` rejects abbreviated flags, such as `--force` for `--force-round` (`specs/022`).
- **`ai-delegate` rejects reviews that did not happen (`specs/021`):** A `SUCCESS` envelope with an empty response or a denied `read_file` now exits `7` (`EMPTY_RESPONSE`, `READ_DENIED`) instead of `0`.
- `architect/spec-challenge` and `reviewer/adversarial-diff-review` are now `v3` and end with a `REVIEW_VERDICT` line.
- **Headless `agy` `plan`-mode zero-shell permissions & non-`SUCCESS` diagnostics (`specs/020`):**
  - `bin/ai-delegate` now passes session-scoped `--settings '{"permissions":{"allow":[],"deny":["command(*)"]}}'` when invoking `agy` (`gemini`) in `plan` mode, preventing headless *Ask* soft-denies from triggering `CancelCascadeInvocation` and neutralizing inherited global/project shell grants without touching `~/.gemini/antigravity-cli/settings.json` or using `--dangerously-skip-permissions`.
  - `bin/ai-delegate` now fails closed with exit code `7` (`DELEGATE_STATUS_ERROR` on `stderr`, empty `stdout` when `.response` is empty) whenever a delegated CLI returns a non-empty JSON `.status` other than `"SUCCESS"`.
  - Bumped `prompts/architect/spec-challenge.md` to `v2` with Parent-evidence verification guidance and an explicit `Unverified (shell denied in headless mode)` fallback.

## [3.3.0] - 2026-12-10
### Added
- **Serverless/D1 Guardrails, Honest Doctor Checks & Version-Agnostic Headers (`specs/019`):**
  - Expanded `templates/AGENTS.md` `## High-Risk Surfaces` with `**/`-prefixed serverless and raw SQL globs (`**/wrangler.toml`, `**/wrangler.json`, `**/wrangler.jsonc`, `**/serverless.*`, `**/vercel.json`, `**/sst.config.*`, `**/samconfig.toml`, `**/db/*.sql`, `**/db/schema.*`, `**/*schema*.sql`, `**/seed.sql`) so both root and monorepo subpackages trigger Tier 3 governance.
  - Added raw SQL / Cloudflare D1 `data` pack detection (`migrations/*.sql`, `schema.sql`, `db/schema.sql`, `src/db/schema.sql`, rejecting symlinks) and `wrangler.json` serverless detection in `bin/lib/detect_packs.py`.
  - Added local-only Wrangler dry-run `build` auto-wiring (`npx --no-install` / `<pm> exec` / `bun run wrangler deploy --dry-run --outdir .wrangler/dry-run`) in `bin/lib/wire_tasks.py` when no explicit `package.json` `build` script exists (add `.wrangler/` to project `.gitignore` if not already ignored).
  - Added read-only, symlink-safe `PROJ-RUNNER` and `PROJ-STUBS` checks in `bin/lib/doctor.py` to warn when the configured task runner (`just`/`make`) is missing from `PATH` or Command Contract verbs remain TODO stubs.
  - Removed stale hardcoded `v2.5`/`v2.6` labels from `rules/{GEMINI,claude-workflow-block}.md` and `templates/{AGENTS,CLAUDE,GEMINI,GLOSSARY}.md`.

### Changed
- **Honest `doctor --project` exit code on freshly bootstrapped repos (`specs/019`):** `ai-workflow doctor --project` now exits `3` (`WARN`, `summary.fail == 0`) instead of `0` on freshly bootstrapped repositories when `just`/`make` is not installed in `PATH` or Command Contract verbs in `justfile`/`Makefile` remain TODO stubs. Existing repositories upgrading to `3.3.0` will see `[MANUAL-MERGE]` notices for updated base templates (`AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `GLOSSARY.md`).

## [3.2.0] - 2026-12-09
### Added
- **Opt-In Error & Resolution Log & Portability Polish (`specs/018`):**
  - Added `packs/core/files/docs/error-log.md` (`<= 45` lines, secret-scan clean) and opt-in `ai-workflow add error-log` (16 modules total), plus behavioral guidance in `GLOBAL_RULES.md`, `templates/AGENTS.md`, and `sdlc-tdd-builder/SKILL.md` to record non-trivial development, pipeline, infra, and runtime errors with root cause, resolution, and prevention (redacting secrets/PII).
  - Replaced hardcoded user paths in `bin/ai-delegate` (preferring executable `$HOME/.local/bin/<bin>` over `PATH`), added `local CDPATH=` and decoupled `--with-hooks` rollback guidance in `install.sh`/`README.md`, and hardened `tests/test_e2e_fixtures.sh` (`GIT_CONFIG_GLOBAL=/dev/null`, `GIT_CONFIG_NOSYSTEM=1`).
- **Portability, Root Onboarding & Real-Fixture E2E Validation (`specs/017`):**
  - Added scannable root `README.md` (`<= 220` lines) covering prerequisites (Linux & macOS with `Bash >= 4`), quickstart, profiles, packs, 15 `ai-workflow add` modules, guardrails, and manual `$HOME` backup rollback.
  - Added portable, idempotent root `install.sh` (`--dry-run`, `--with-hooks`, `--force-backup`, `--backup-dir`, `--skip-doctor`) with `Bash >= 4`/`git`/`python3 >= 3.10`/`PyYAML` preflight checks, non-invasive `PATH` guidance, and `doctor --global` validation; registered `install.sh` as a High-Risk Surface in `AGENTS.md`.
  - Replaced GNU-only `readlink -f/-m` calls across `bin/ai-workflow`, `bin/project-bootstrap` (with batched single-process boundary validation), and `bin/ai-delegate`; added `ai-workflow version` (`--version`/`-v`), unified clone-path `resolve_root()`, and updated `ai-workflow help` with `PROFILES:`, `PACKS:`, and `INSTALL:`.
  - Added offline E2E validation suite `tests/test_e2e_fixtures.sh` (`S17.1`–`S17.5`) exercising `install.sh` and four realistic project fixtures (API Serverless, React Native/Expo, Monorepo, and IaC/Cloud/K8s with `pre-tool-guard.py` JSON verification) in `< 30s` with `+0` B global rule footprint.
- **Real `ai-app` & `mobile` Domain Packs (`specs/016`):**
  - Populated `packs/ai-app` with `docs/ai-app-checklist.md`, `docs/ai-owasp-llm-threat-model.md` (`LLM01`–`LLM10`), `docs/ai-observability-finops.md` (OTel `gen_ai.*`, TTFT/TPOT, FinOps budgets), `docs/ai-streaming-error-patterns.md` (SSE/`ReadableStream`, `AbortController`, RFC 9457), `evals/product/golden-dataset.jsonl`, `evals/product/eval-config.json` (date-stamped pinned model IDs), and `pack-ai-app` skill (`<= 40` lines).
  - Populated `packs/mobile` (React Native / Expo) with `docs/mobile-quality-checklist.md`, `docs/mobile-security-permissions.md` (`expo-secure-store`/Keychain/Keystore, `AsyncStorage`/`EXPO_PUBLIC_*` guardrails, `PrivacyInfo.xcprivacy`), `docs/mobile-deep-links.md` (`apple-app-site-association`, `assetlinks.json`), `docs/mobile-testing-release.md` (RNTL, Maestro/Detox, EAS/`runtimeVersion`), `eas.json.example`, `e2e/maestro/smoke.yaml`, and `pack-mobile-rn` skill (`<= 40` lines).
  - Wired `docs/ai-app-checklist.md` and `docs/mobile-quality-checklist.md` into `STANDARD_DOMAIN_EXPORTS` (`bin/lib/detect_packs.py`) and added dynamic opt-in `ai-workflow add ai-app|mobile` modules (`bin/lib/add_module.py`, `bin/ai-workflow`) with `+0` B global rule footprint.
- **DevOps, Cloud & Kubernetes Guardrails (`specs/015`):**
  - Fail-closed read-only/dry-run `PreToolUse` guardrails in `hooks/pre-tool-guard.py` for `kubectl`, `helm`, `ansible`/`ansible-playbook`/`ansible-pull`/`ansible-vault`, `aws`, `gcloud`, and `az`, plus secret-read denials (`CLOUD_SECRET_READ_FORBIDDEN`), targeted destructive `docker`/`podman` denylist, and lookaround `CLOUD_RAW_BACKSTOP_PATTERNS` for wrappers and interpreters.
  - Strictly opt-in scaffolding via `ai-workflow add k8s-gitops|cloud-aws|cloud-gcp|toolchain`: hardened K8s base manifests (`packs/infra/files/k8s/base/`), OPA v1 `k8s_security.rego` + fixtures, AWS/GCP OIDC remote-state overlays, SOPS/External Secrets guide, and exact semver-pinned `packs/core/files/mise.toml` (`+0` B global budget impact).
- **Smart Bootstrap, Profiles & On-Demand Scaffolding (`specs/014`):**
  - `--profile minimal|standard|full` in `bin/project-bootstrap` / `ai-workflow init` (recorded as `profile` in `.ai-workflow.yml`).
  - `ai-workflow add <module> [path] [--dry-run] [--force]` (`bin/lib/add_module.py`) for opt-in scaffolding (`ci`, `docker`, `devcontainer`, `sre`, `docs`, `api-contracts`, `data-docs`, `release`, `templates`) with symlink/path-escape preflight (`exit 6`).
  - Safe static task-runner auto-wiring (`bin/lib/wire_tasks.py`) for `justfile` and `Makefile` from `package.json`, `pyproject.toml`, `go.mod`, and `infra/*.tf` with strict script-key allowlisting.
  - Trait, monorepo (`apps/*`, `services/*`, `packages/*`), serverless, `data`, `infra`, and `ai-app` auto-detection in `bin/lib/detect_packs.py`, plus `mobile -> web` false-positive fix and `[SKIP-CONFLICT]` guard for `biome.json` when ESLint/Prettier config is present.

### Changed
- **Allow agent `Co-Authored-By` trailers (`specs/018`):** Removed the AI `Co-Authored-By` trailer rejection from `hooks/commit-guard.sh` (invoked directly by `templates-optional/lefthook.yml`) and global/template rules, amended ADR 0004 (`2026-12-09`), and updated `docs/enforcement-matrix.md`. Conventional Commits (with `Merge`/`Revert`/`fixup!`/`squash!` exemptions) and the `<= 400` authored changed lines cap remain enforced.
- **Additive `docs/error-log.md` on `full` / legacy upgrades (`specs/018`):** `ai-workflow upgrade` on `full` or profile-less legacy (`v3.0`/`v3.1`) manifests adds `docs/error-log.md` non-destructively (existing files preserved).
- **Additive `ai-app` & `mobile` pack upgrades and Maestro E2E default (`specs/016`):** Existing repositories whose `.ai-workflow.yml` enables `ai-app` or `mobile` will receive the new pack-scoped skill copies (`minimal`), master checklist + skill (`standard`), or all 6 pack exports + skill (legacy `v3.0`/`v3.1` manifests without `profile`, defaulting to `full`) non-destructively on `ai-workflow upgrade`. `packs/mobile/pack.json` updates `commands.e2e` from `npx detox test` to `maestro test e2e/maestro/smoke.yaml` (scaffolded under `--profile full` or `ai-workflow add mobile`).
- **Breaking CLI defaults (`specs/014`):** `ai-workflow init` now defaults to `--profile minimal` on `in-progress`/`legacy` repositories (`standard` on `greenfield`), emits a single task runner matching `--task-runner` (`justfile` or `Makefile`), and defaults `--ci-provider` from `both` to `auto` (inferred locally from `.git/config`). Pass `--profile full --ci-provider both` for legacy `v3.1.0` output.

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
