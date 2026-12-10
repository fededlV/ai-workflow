# Specification: `016-ai-app-and-mobile-packs`

- **Change ID:** `016-ai-app-and-mobile-packs`
- **Status:** `Approved` <!-- Approved by human on 2026-12-09 after Round 3 Spec-Challenge READY FOR APPROVAL -->
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `bin/ai-workflow`, plus CLI libs `bin/lib/detect_packs.py`, `bin/lib/add_module.py`)
- **Surfaces:** `packs/ai-app/**`, `packs/mobile/**`, `bin/lib/detect_packs.py`, `bin/lib/add_module.py`, `bin/ai-workflow`, `tests/test_ai_app_mobile_packs.sh`, `tests/run_all.sh`, `CHANGELOG.md`
- **Product Brief:** `N/A (Block 3 of v3.2 real domain packs for AI/LLM and React Native/Expo mobile applications)`
- **Target Release:** `v3.2` (Block 3)
- **Related ADRs:** `docs/adr/0002-pack-and-profile-architecture.md`, `docs/adr/0003-unified-command-contract-task-runner.md`
- **Baseline Commit:** `fda1b6d`
- **Created:** `2026-12-09`

---

## 1. Problem & Objective

Although `bin/lib/detect_packs.py` (`specs/014`) already auto-detects `ai-app` (OpenAI, Anthropic, Google GenAI, LangChain, LlamaIndex, LiteLLM, Vercel AI SDK) and `mobile` (React Native, Expo) repositories, both domain packs are currently empty stubs (`exports: []`, `skills: []`):

1. **Empty `packs/ai-app`:** Projects building LLM/GenAI features receive zero domain guidance, checklists, or starter artifacts for product evals, OWASP LLM Top 10 defenses, GenAI observability/FinOps cost guardrails, or Full-Stack AI streaming/error resilience.
2. **Empty `packs/mobile`:** React Native / Expo projects (such as `finance-app`) receive zero domain guidance or starter configs for EAS Build/Update profiles, secure keychain/keystore storage, runtime OS permissions, validated deep links, or RNTL/Maestro testing.
3. **No profile-aware or on-demand scaffolding for these domains:** `--profile standard` has no domain checklists for `ai-app`/`mobile`, `--profile full` installs nothing from either pack, and `ai-workflow add` has no `ai-app` or `mobile` opt-in modules for existing `--profile minimal` repos.

**Objective:** Populate `packs/ai-app` and `packs/mobile` with high-signal, offline-verifiable domain checklists, concise architecture/security guides, starter configs/datasets, and pack-scoped skills (`<= 40` lines each); wire profile-aware exports (`minimal` = skills only, `standard` = concise checklist + skill, `full` = all exports + skill); expose opt-in `ai-workflow add ai-app` and `ai-workflow add mobile` derived directly from `pack.json` `exports`; verify `ai-workflow upgrade` behavior across profiles; and keep global rule footprint strictly `+0` bytes vs baseline `fda1b6d`.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **`packs/ai-app` (GenAI / LLM Application Domain Pack):**
    - `packs/ai-app/pack.json`: declare all 6 `exports`, `skills: ["pack-ai-app"]`, and `commands: {"eval": "npx promptfoo eval"}`.
    - `packs/ai-app/files/docs/ai-app-checklist.md` (`<= 30` lines): concise master checklist covering OWASP LLM Top 10, structured outputs, product eval gates, GenAI cost/latency budgets, and streaming/error UX. *(Included in `STANDARD_DOMAIN_EXPORTS`)*
    - `packs/ai-app/files/docs/ai-owasp-llm-threat-model.md` (`<= 55` lines): actionable OWASP LLM Top 10 (`LLM01`–`LLM10`) mitigation matrix (untrusted context delimiters, tool-call least privilege & human-in-the-loop for mutating actions, PII scrubbing before model calls, schema-validated outputs, RAG ACL enforcement, model/prompt supply-chain pinning).
    - `packs/ai-app/files/docs/ai-observability-finops.md` (`<= 55` lines): GenAI observability & FinOps guide covering OpenTelemetry GenAI semantic conventions (`gen_ai.system`, `gen_ai.request.model`, `gen_ai.usage.input_tokens`, `gen_ai.usage.output_tokens`), TTFT/TPOT/p95 latency SLOs, per-tenant token/dollar rate limits, prompt caching, fallback routing, and zero-PII prompt/completion logging policy.
    - `packs/ai-app/files/docs/ai-streaming-error-patterns.md` (`<= 55` lines): Full-Stack AI streaming & error resilience patterns covering SSE/`ReadableStream` framing, client/server `AbortController` cancellation to stop runaway token billing, partial/final JSON schema validation, jittered retries on 429/529 (never retrying non-idempotent tool calls), circuit breaking/fallback, and RFC 9457 error envelopes without leaking provider keys or raw prompts.
    - `packs/ai-app/files/evals/product/golden-dataset.jsonl`: starter product eval golden dataset (`>= 5` valid JSONL cases with unique `id`, `category`, `input`, `expected_behavior`, `must_include`, `must_not_include`, `max_latency_ms`) covering `happy_path`, `prompt_injection`, `pii_refusal`, `grounding`, and `structured_output`, using benign placeholders (zero key-like strings that would trip `secret_scan`).
    - `packs/ai-app/files/evals/product/eval-config.json`: declarative product eval & budget gate config (`schema_version: 1`, `dataset`, `thresholds` for `min_pass_rate`, `min_injection_block_rate`, `max_p95_ttft_ms`, `max_p95_latency_ms`, `max_cost_usd_per_1k_requests`, and date-stamped pinned model IDs matching `^.+-(?:20\d{2}-\d{2}-\d{2}|20\d{6})$`).
    - `packs/ai-app/skills/pack-ai-app/SKILL.md`: concise pack-scoped skill (`<= 40` lines, valid YAML frontmatter, zero prose duplication vs `GLOBAL_RULES.md`).
  - **`packs/mobile` (React Native / Expo Domain Pack):**
    - `packs/mobile/pack.json`: declare all 6 `exports`, `skills: ["pack-mobile-rn"]`, and `commands: {"e2e": "maestro test e2e/maestro/smoke.yaml"}`.
    - `packs/mobile/files/docs/mobile-quality-checklist.md` (`<= 30` lines): concise master checklist covering EAS Build/Update channels, `SecureStore`/Keychain vs `AsyncStorage`, runtime OS permissions & store privacy manifests, universal/app links, offline/retry resilience, accessibility, and store release gates. *(Included in `STANDARD_DOMAIN_EXPORTS`)*
    - `packs/mobile/files/docs/mobile-security-permissions.md` (`<= 55` lines): secure storage (`expo-secure-store` / iOS Keychain / Android Keystore — never tokens/PII in `AsyncStorage` or `EXPO_PUBLIC_*`), just-in-time runtime permissions with graceful denial & Settings deep link, iOS `PrivacyInfo.xcprivacy` & Android Data Safety alignment, TLS/certificate hygiene, and `expo-updates` code signing.
    - `packs/mobile/files/docs/mobile-deep-links.md` (`<= 55` lines): deep linking & navigation contract covering custom URI schemes vs Universal Links (`apple-app-site-association`) and Android App Links (`assetlinks.json`), Expo Router / React Navigation typed route validation, auth-gated deferred deep links, and strict URL parameter sanitization to prevent open-redirect or parameter-injection bugs.
    - `packs/mobile/files/docs/mobile-testing-release.md` (`<= 55` lines): mobile testing pyramid & release gates covering Jest + React Native Testing Library (unit/component), Maestro/Detox E2E critical flows, EAS Build profiles (`development`, `preview`, `production`) with `autoIncrement`, EAS Update channel & `runtimeVersion` (`fingerprint`) compatibility, and App Store / Play Store pre-submission gates.
    - `packs/mobile/files/eas.json.example`: hardened Expo Application Services (`eas.json`) starter with `cli.appVersionSource: "remote"`, `development`, `preview`, and `production` (`autoIncrement: true`) build profiles, isolated `channel` values, and zero hardcoded secrets or non-empty `KEY|TOKEN|SECRET|PASSWORD` values in `env`.
    - `packs/mobile/files/e2e/maestro/smoke.yaml`: valid 2-document Maestro E2E smoke flow starter (`docs[0].appId` string + `docs[1]` list with `launchApp` and at least one `assertVisible`, zero real credentials).
    - `packs/mobile/skills/pack-mobile-rn/SKILL.md`: concise pack-scoped skill (`<= 40` lines, valid YAML frontmatter, zero prose duplication vs `GLOBAL_RULES.md`).
  - **Profile Filtering & On-Demand `ai-workflow add`:**
    - `bin/lib/detect_packs.py`: add `"docs/ai-app-checklist.md"` and `"docs/mobile-quality-checklist.md"` to `STANDARD_DOMAIN_EXPORTS`.
    - `bin/lib/add_module.py`: add `"ai-app"` and `"mobile"` to `VALID_MODULES`, dynamically deriving the file list from `available[module].get("exports", [])` (zero manual drift) with full `--dry-run`, idempotency, `--force` backup, and symlink `exit 6` (`BOUNDARY_VIOLATION`) enforcement.
    - `bin/ai-workflow`: update the `add <module>` help line to include `ai-app|mobile`.
  - **Verification & Documentation:**
    - `tests/test_ai_app_mobile_packs.sh`: offline verification suite covering `S16.1`–`S16.5`.
    - Register `tests/test_ai_app_mobile_packs.sh` in `tests/run_all.sh` and record Block 3 in `CHANGELOG.md` (including `### Changed` notes for `ai-workflow upgrade` additive pack files and `packs/mobile` `commands.e2e` switching to Maestro).
- **Out of Scope:**
  - Live LLM API calls, Promptfoo execution, Expo/EAS cloud builds, or iOS/Android simulator execution (all verification runs 100% offline).
  - Modifying `GLOBAL_RULES.md`, `rules/*.md`, or global skills (`+0` B global context impact vs `fda1b6d`).
  - Modifying `hooks/pre-tool-guard.py`.

---

## 3. Acceptance Criteria (Falsifiable)

- **`S16.1` (`packs/ai-app` Content, Schemas, Golden Dataset, Secret Scan & Skill):**
  - **Given:** `packs/ai-app/pack.json`, `packs/ai-app/files/**`, and `packs/ai-app/skills/pack-ai-app/SKILL.md`.
  - **When:** Running `python3 -B tests/validate_schemas.py --packs`, `bin/lib/secret_scan.scan_file()` over every file in `packs/ai-app/`, and structural checks in `tests/test_ai_app_mobile_packs.sh`.
  - **Then:**
    - `packs/ai-app/pack.json` declares all 6 exports, `skills: ["pack-ai-app"]`, and `commands.eval`; `validate_schemas.py --packs` exits `0` with 0 collisions and 0 prose duplication vs `GLOBAL_RULES.md`.
    - `secret_scan.scan_file()` returns `0` findings across every file in `packs/ai-app/`.
    - `evals/product/golden-dataset.jsonl` has `>= 5` valid JSON objects with unique non-empty `id`, `category`, `input`, `expected_behavior`, both `must_include` and `must_not_include` present as lists (with at least one non-empty per case), and positive integer `max_latency_ms`; covers all 5 categories: `happy_path`, `prompt_injection`, `pii_refusal`, `grounding`, `structured_output`.
    - `evals/product/eval-config.json` is valid JSON with `schema_version == 1`, numeric thresholds (`min_pass_rate`, `min_injection_block_rate`, `max_p95_ttft_ms`, `max_p95_latency_ms`, `max_cost_usd_per_1k_requests`), and a non-empty `models` list where every model ID string matches `^.+-(?:20\d{2}-\d{2}-\d{2}|20\d{6})$` (rejecting `:latest` and floating aliases like `gpt-4o`).
    - `docs/ai-owasp-llm-threat-model.md` explicitly covers `LLM01` through `LLM10`; `docs/ai-observability-finops.md` references OpenTelemetry `gen_ai.` attributes and `TTFT`; `docs/ai-streaming-error-patterns.md` covers `AbortController`, SSE/`ReadableStream`, and `RFC 9457`.
    - `packs/ai-app/skills/pack-ai-app/SKILL.md` is `<= 40` lines with valid frontmatter (`name: pack-ai-app`).

- **`S16.2` (`packs/mobile` Content, Schemas, EAS Config, Maestro Smoke, Secret Scan & Skill):**
  - **Given:** `packs/mobile/pack.json`, `packs/mobile/files/**`, and `packs/mobile/skills/pack-mobile-rn/SKILL.md`.
  - **When:** Running `python3 -B tests/validate_schemas.py --packs`, `bin/lib/secret_scan.scan_file()` over every file in `packs/mobile/`, and structural checks in `tests/test_ai_app_mobile_packs.sh`.
  - **Then:**
    - `packs/mobile/pack.json` declares all 6 exports, `skills: ["pack-mobile-rn"]`, and `commands.e2e`; `validate_schemas.py --packs` exits `0`.
    - `secret_scan.scan_file()` returns `0` findings across every file in `packs/mobile/`.
    - `eas.json.example` is valid JSON with `cli.appVersionSource == "remote"`, `build.development`, `build.preview`, and `build.production` (`autoIncrement == true`), distinct `channel` strings, and zero non-empty literal values under any `env` key matching `(?i)(KEY|TOKEN|SECRET|PASSWORD)`.
    - `e2e/maestro/smoke.yaml` parses via `list(yaml.safe_load_all(...))` with `len(docs) == 2`, `isinstance(docs[0].get("appId"), str)` and non-empty, and `isinstance(docs[1], list)` containing a `launchApp` step and at least one `assertVisible` step.
    - `docs/mobile-security-permissions.md` covers `expo-secure-store`/`Keychain`/`Keystore`, `AsyncStorage` prohibition for secrets, `EXPO_PUBLIC_`, and `PrivacyInfo.xcprivacy`; `docs/mobile-deep-links.md` covers `apple-app-site-association` and `assetlinks.json`; `docs/mobile-testing-release.md` covers `runtimeVersion`, `EAS`, and `Maestro`/`Detox`.
    - `packs/mobile/skills/pack-mobile-rn/SKILL.md` is `<= 40` lines with valid frontmatter (`name: pack-mobile-rn`).

- **`S16.3` (Profile-Aware Bootstrap Behavior & Multi-Domain Minimal Budget):**
  - **Given:** Three `in-progress` git repos (each initialized with an `origin` remote and 8 commits, matching `init_git_repo` in `tests/test_smart_bootstrap.sh`): (a) AI-App repo (`package.json` with `openai`), (b) React Native/Expo repo (`package.json` with `react-native`, `expo`), and (c) Combined RN/Expo + AI repo (`react-native`, `expo`, `openai`).
  - **When:** Running `ai-workflow init --profile minimal|standard|full --dry-run` on (a) and (b), `--profile minimal --dry-run` on (c), and `bash tests/test_smart_bootstrap.sh`.
  - **Then:**
    - `--profile minimal`: emits the pack skill (`pack-ai-app` / `pack-mobile-rn`) and **zero** pack `exports`. In `in-progress` entry mode, single-domain RN/Expo `minimal` file count is `9 <= 10` (`S14.1(a)` passes); combined RN/Expo + AI `minimal` detects `[core,lang-ts,ai-app,mobile]`, emits **zero** pack `exports`, and has exact count `11` (`<= 10 + 2` per extra domain pack with a skill).
    - `--profile standard`: of the paths declared in `packs/<pack>/pack.json` `exports`, the emitted set is **exact** — `{"docs/ai-app-checklist.md"}` for `ai-app` and `{"docs/mobile-quality-checklist.md"}` for `mobile` — plus the 2 pack skill copies (and none of `evals/product/*`, `eas.json.example`, `e2e/maestro/*`).
    - `--profile full`: emits all 6 exports + 2 pack skill copies for each respective pack.

- **`S16.4` (On-Demand `ai-workflow add ai-app|mobile`, `--force` Backup, Nested Symlink Guard & `+0` B Budget):**
  - **Given:** Temp repos initialized with `--profile minimal --yes` and an isolated `HOME="$ISO_HOME"`.
  - **When:** Running `ai-workflow add <mod> <repo> --dry-run`, live `add`, second idempotent `add`, modified-file `--force` overwrite, and nested-symlink destination (`evals` for `ai-app`, `e2e/maestro` for `mobile`) for both `ai-app` and `mobile`; plus `verify_budgets.py` and `git diff --quiet fda1b6d..HEAD -- GLOBAL_RULES.md rules/ plugins/sdlc-studio/skills/`.
  - **Then:**
    - `--dry-run` exits `0` with zero filesystem writes and lists the exact set of 6 paths matching `packs/<mod>/pack.json` `exports`.
    - Live `add` creates all 6 files; second run reports `Done: 0 created, 0 overwritten, 6 preserved.`.
    - After modifying an installed file (`docs/ai-app-checklist.md` / `docs/mobile-quality-checklist.md`), `HOME="$ISO_HOME" ai-workflow add <mod> <repo> --force` reports `[OVERWRITE]`, writes a backup under `"$ISO_HOME/.ai-setup-backup/add-<mod>-*"`, and leaves the real `$HOME` untouched.
    - Nested symlink destinations (`<repo>/evals` for `ai-app`, `<repo>/e2e/maestro` for `mobile`) exit `6` (`BOUNDARY_VIOLATION`) with zero writes.
    - `python3 -B tests/verify_budgets.py` and `git diff --quiet fda1b6d..HEAD -- GLOBAL_RULES.md rules/ plugins/sdlc-studio/skills/` exit `0` (`+0` B global rule footprint).

- **`S16.5` (`ai-workflow upgrade` Behavior Across Existing Repo Profiles):**
  - **Given:** Three pre-016 `in-progress` git repos under isolated `HOME="$ISO_HOME"`:
    - (a) RN/Expo repo initialized via `ai-workflow init <repo> --profile minimal --yes`, then deleting the 016 skill copies (`rm -rf .agents/skills/pack-mobile-rn .claude/skills/pack-mobile-rn`) to simulate a pre-016 `minimal` repo.
    - (b) AI-App repo initialized via `ai-workflow init <repo> --profile standard --yes`, then deleting the 016 artifacts (`rm -rf .agents/skills/pack-ai-app .claude/skills/pack-ai-app docs/ai-app-checklist.md`) to simulate a pre-016 `standard` repo.
    - (c) RN/Expo repo with a legacy `.ai-workflow.yml` containing `workflow_version: "3.1.0"` and `packs: [core, lang-ts, mobile]` (no `profile` key, defaulting to `full`) plus an existing user-customized `AGENTS.md`.
  - **When:** Running `ai-workflow upgrade <repo> --dry-run` and live `ai-workflow upgrade <repo>`.
  - **Then:**
    - (a) `minimal` creates **only** the 2 `pack-mobile-rn` skill files (`.agents/skills/pack-mobile-rn/SKILL.md`, `.claude/skills/pack-mobile-rn/SKILL.md`) and **zero** `mobile` exports.
    - (b) `standard` creates `docs/ai-app-checklist.md` + the 2 `pack-ai-app` skill files and **none** of the remaining 5 `ai-app` exports.
    - (c) legacy no-`profile` (`full`) creates all 6 `mobile` exports + 2 `pack-mobile-rn` skill files while preserving the existing `AGENTS.md` byte-identically.

---

## 4. Non-Functional Requirements (NFRs)

- **Security:** Zero findings from `bin/lib/secret_scan.scan_file()` across all files in `packs/ai-app/` and `packs/mobile/`; zero real API keys, tokens, signing keystores, or PII; `ai-workflow add` preserves preflight nested-symlink/path-escape `BOUNDARY_VIOLATION` (`exit 6`).
- **Performance & Context Budget:** Global rule footprint change vs `fda1b6d` is strictly `+0` bytes (baseline: Antigravity `4666 B`, Claude `4823 B`); pack skills are `<= 40` lines each; `minimal` bootstrap (`in-progress` entry mode) stays `<= 10` files for single-domain repos (`9` for RN/Expo) and `<= 10 + 2 * (domain_packs_with_skills - 1)` for multi-domain repos (`11` for RN/Expo + AI).
- **Reliability & Offline Determinism:** All tests run 100% offline with zero network calls and zero side effects (`S13.4`).
- **Maintainability:** Zero prose duplication (`>= 50` chars) against `GLOBAL_RULES.md`; all slices `<= 400` authored changed lines.

---

## 5. Risks & Tradeoffs

- **Minimal profile file count for multi-domain repos:** Because `collect_pack_exports` installs 2 copies (`.agents/skills/` and `.claude/skills/`) per non-core pack skill even in `minimal` profile, a single-domain RN/Expo repo stays at `9 <= 10` files (`S14.1(a)` preserved), while a combined RN/Expo + AI repo reaches `11` files (`7` base + `2` `pack-mobile-rn` + `2` `pack-ai-app`). This is accepted and bounded by `10 + 2 * (extra_domain_packs_with_skills)` rather than altering cross-agent skill placement architecture in Block 3.
- **Additive `ai-workflow upgrade` on legacy (no-`profile`) repos:** Existing v3.0/v3.1 repos whose `.ai-workflow.yml` omits `profile` default to `full` and will receive the 6 new pack exports + 2 skill files non-destructively on `ai-workflow upgrade` (documented in `CHANGELOG.md` `### Changed` and tested in `S16.5`).
- **Pack `commands` conventions:** `packs/mobile/pack.json` updates `commands.e2e` from `npx detox test` to `maestro test e2e/maestro/smoke.yaml` (matching the shipped Maestro smoke flow; note `smoke.yaml` is scaffolded under `--profile full` or `ai-workflow add mobile`, documented in `CHANGELOG.md`). `packs/ai-app/pack.json` declares `commands.eval: "npx promptfoo eval"` (following the `packs/infra` precedent for domain-specific verbs beyond the 10-verb ADR 0003 core contract).
- **Starter configs use `.example` where project-specific:** `eas.json.example` avoids overwriting or conflicting with an existing `eas.json` while giving teams a copy-ready hardened template.

---

## 6. Rollback

- **Repository rollback:** Revert commits `T1a`–`T3` (`git revert --no-edit <T1a>^..<T3>`) to restore `packs/ai-app` and `packs/mobile` to empty stubs, remove `ai-app|mobile` from `bin/lib/add_module.py` and `bin/ai-workflow` help, and remove the two entries from `STANDARD_DOMAIN_EXPORTS`. Re-run `bash tests/run_all.sh`.
- **Consumer repo cleanup (if already upgraded):** Delete the additive exported files (`docs/ai-*.md`, `evals/product/*` or `docs/mobile-*.md`, `eas.json.example`, `e2e/maestro/smoke.yaml`) and remove `.agents/skills/pack-{ai-app,mobile-rn}` and `.claude/skills/pack-{ai-app,mobile-rn}`. No existing user files are ever overwritten during `upgrade`.
