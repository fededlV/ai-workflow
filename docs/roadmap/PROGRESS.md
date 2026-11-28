# Estado de Progreso — Planificación Integral `ai-workflow` v2.5 → v3.x

> **Estado actual:** **ROADMAP INTEGRAL `v2.5 → v3.x` 100% COMPLETADO (`v2.6`, `v2.7`, `v3.0`, `v3.x` Waves 1 & 2 — las 13 specs `001`..`013` + `006b` implementadas, auditadas cross-vendor y endurecidas; `+0` B en reglas globales, `+0` skills globales, `S13.4` cero efectos secundarios).**
> **Prompt fuente (copia intacta):** [SOURCE-PROMPT.md](./SOURCE-PROMPT.md) (copiado desde `~/Downloads/PROMPT-plan-mejoras-ai-workflow.md` sin modificar el original).
> **Regla crítica:** Modo **planificación, solo lectura**. Cero archivos existentes modificados; todos los artefactos en `Status: Draft` / `Proposed`.

---

## Cómo retomar en la próxima sesión

Cuando el usuario apruebe y responda las decisiones en [open-questions.md](./open-questions.md) (`OQ-1`..`OQ-9`):
1. Opcionalmente ejecutar el **Spec-Challenge cross-vendor** sugerido al final de [ROADMAP.md](./ROADMAP.md) (`ai-delegate claude --prompt-id architect/spec-challenge`).
2. Ejecutar **Fase 0 (Higiene)** con autorización humana (`P-01`, `P-03`, `P-06`, `P-09`).
3. Cambiar `Status: Draft` → `Status: Approved` en las specs del primer release (`v2.6`: `001`, `002`, `003`, `006` Etapa 1) e iniciar implementación TDD slice por slice.

---

## Estado General por Fases

| Fase | Descripción | Estado | Artefactos |
| :--- | :--- | :--- | :--- |
| **Fase 1** | Verificación del estado real y baseline (`P-01..P-09`, `A..E` — 46 IDs) | **COMPLETADA** | `docs/roadmap/SOURCE-PROMPT.md`, `docs/roadmap/00-baseline.md` |
| **Fase 2** | Clasificación de todos los IDs y agrupación en 13 épicas/specs (`001`..`013`) | **COMPLETADA** | `docs/roadmap/00-baseline.md` (§3), `docs/roadmap/traceability.md` |
| **Fase 3** | ADRs de decisiones estructurales (`Status: Proposed`) | **COMPLETADA** | `docs/adr/0002`..`0006` (5 ADRs) |
| **Fase 4** | Redacción de 13 specs y 13 `tasks.md` (`specs/001`..`013`, `Status: Draft`) | **COMPLETADA** | 26 archivos en `specs/001`..`013/` |
| **Fase 5** | Documentos consolidados del roadmap | **COMPLETADA** | `ROADMAP.md`, `roles-matrix.md`, `traceability.md`, `open-questions.md` |
| **Fase 6** | Autochequeo adversarial + verificación final de DoD | **COMPLETADA** | `ROADMAP.md` (§8) + propuesta Spec-Challenge cross-vendor |

---

## Registro de Sesiones

### Sesión 1 — `2026-11-27`
- Completadas **Fases 1, 2 y 3**: `SOURCE-PROMPT.md`, `00-baseline.md`, `PROGRESS.md` y 5 ADRs estructurales (`0002`..`0006`, `Proposed`).

### Sesión 2 — `2026-11-27`
- Completadas **Fases 4, 5 y 6**: 13 specs + `tasks.md` (`001`..`013`), `roles-matrix.md`, `traceability.md`, `open-questions.md`, `ROADMAP.md` y autochequeo adversarial.

### Sesión 3 — `2026-11-27`
- **Decisiones humanas registradas:** `OQ-1`..`OQ-9` resueltas en `open-questions.md`; ADRs `0002`..`0006` pasados a `Status: Accepted`.
- **Fase 0 (Higiene) verificada sin rotura:** `P-01` confirmado como snippet inocuo de permiso de comando (`GOOGLE_API_KEY=...`); `P-03` confirmado como complementario (`engram@engram` aporta hooks+skill, `~/.claude.json` aporta MCP server).
- **Spec-Challenge Cross-Vendor (Claude Opus, Rondas 1 y 2):**
  - Ronda 1 detectó 7 blockers + hallazgos importantes/menores (Tier de `001`, nombres de recetas `test-diff`/`fmt-fix` para `just`, protocolo de hooks, `handoff.md`, alcance v2.6 de `006`, `python3 -B`, `readlink -f`, etc.) — **todos corregidos**.
  - Ronda 2 detectó 1 blocker restante (`B1`: protocolo nativo de Antigravity `toolCall` stdin + exit `0` `{"decision": "deny"|"ask"|"allow"}` stdout, verificado en `agy-customizations/docs/hooks.md:183-219`) + ajustes menores (`S3.6` para `ci-spec-gate.py`, `--exceptions`/`--today`/mapeo SARIF en `006`, splits `T1a`/`T1b` y `T2a`/`T2b` para mantener slices `<= 400` líneas) — **todos corregidos**.
- **Siguiente paso inmediato:** Aprobación explícita del usuario (`Status: Approved`) para `specs/001`, `002`, `003`, `006` → iniciar implementación TDD de **v2.6** empezando por `specs/001` (`T1` → `T2` → `T3`).

### Sesión 4 — `2026-11-27`
- **Release `v2.6` implementada por completo (TDD Red → Green, 10 Conventional Commits locales, 79/79 tests PASS en `bash tests/run_all.sh`):**
  - **`specs/001`** (`2632008`, `c18cb7c`): 10-verb Command Contract (`AGENTS.md`, `justfile`, `Makefile` con `test-diff`/`fmt-fix`), NFRs + `Surfaces:`, 5 variantes brownfield en `templates-optional/spec-variants/`, `ai-workflow new-spec --type` con exit `2`.
  - **`specs/002`** (`e947db8`, `10fb553`, `e2b4e04`): `bin/lib/secret_scan.py` (redacción estricta), `tests/test_t5_secret_hygiene.sh`, `bin/lib/doctor.py` (`--global`/`--project`/`--json`, exit `0|1|2|3`, `python3 -B`, `readlink -f`), `tests/test_doctor.sh`.
  - **`specs/003`** (`3127603`, `67f80e6`, `45de947`): `hooks/pre-tool-guard.py` (contratos nativos Claude + Antigravity, `shlex` anti-evasión, `git push` ask, autoprotección, spec gate por `Surfaces:`, latencia mediana ~40–56ms), `hooks/commit-guard.sh`, `hooks/ci-spec-gate.py`, `hooks/sync_hooks.py` (`sync-links --with-hooks --dry-run` preservando Orca), `templates-optional/lefthook.yml`, `docs/enforcement-matrix.md`, `tests/test_hooks.sh`.
  - **`specs/006`** (`e22dd3e`, `3c54743`): `scripts/run-devsecops-scan.sh` (`--stage 1`, `--no-docker`, `--use-docker` digest-pinned, `--ci`), `scripts/validate_security_exceptions.py` (JSON sin PyYAML), `scripts/check_severity_gate.py` (SARIF Critical+High + waivers), `scripts/check_dep_typosquat.py`, `prompts/reviewer/devsecops-audit.md`, `templates-optional/{renovate,security-policy}.json`, `tests/test_devsecops.sh`.
- **Qué queda pendiente al retomar con `"Seguir con lo que queda pendiente"`:**
  1. Correr **Adversarial Diff Review cross-vendor** (`ai-delegate claude --prompt-id reviewer/adversarial-diff-review`) sobre el diff de `v2.6` (`65e64d8..HEAD`) y aplicar cualquier hallazgo bloqueante.
  2. Preguntar al humano si desea activar los hooks en vivo (`ai-workflow sync-links --with-hooks --dry-run` → aplicar con backup).
  3. Commitear los docs de planificación (`docs/roadmap/`, `docs/adr/0002..0006`, `specs/001..013`) si el usuario lo confirma.
  4. Iniciar **Release `v2.7`** (`specs/004-brownfield-entry-modes` y `specs/005-testing-threat-modeling-and-evals`): Spec-Challenge → `Status: Approved` → TDD.

### Sesión 5 — `2026-11-27`
- **Adversarial Diff Review Cross-Vendor (Claude Opus, Rondas 1 y 2) sobre Release `v2.6`:**
  - **Ronda 1** detectó 8 blockers (`B1`–`B8`) + bug de `Co-Authored-By` en `commit-guard.sh` (`@gmail.com`/`Kai` matcheando `AI`).
  - **Fixes aplicados (TDD, 3 commits):**
    - `3219728` (`B1`, `B2`, `B8`, `commit-guard.sh`): endurecimiento del parser de `hooks/pre-tool-guard.py`, fix de dotfile globs (`.github/workflows/**`) en `pre-tool-guard.py` y `ci-spec-gate.py`, splicing JSON byte-idéntico en `hooks/sync_hooks.py`, y regex word-bounded en `hooks/commit-guard.sh`.
    - `341c477` (`B3`, `B4`, `B5`, `B6`, typosquat): eliminado `requiredStatusChecks: null` en `renovate.json`, validación de digests reales `@sha256:<64-hex>` en `run-devsecops-scan.sh`, ejecución de los 3 scanners a SARIF conectados a `check_severity_gate.py` (OQ-8), severidad case-insensitive + fallback a `rules[].defaultConfiguration.level` + `SEVERITY_BLOCK` en waivers vencidos, y guard para nombres cortos (`vue`).
    - `5489162` (`B7`): `doctor.py` ampliado con MCP duplicados reales (`P-03`), overlaps de skills (`P-06`), escaneo de `rules/*.md`, validación JSON de `hooks.json`/`state.json`, checks `--project` de `specs/` y `.gitignore` (`.env`, `*.pem`, `*.key`), más keys prefijadas y `Bearer` en `secret_scan.py`.
  - **Ronda 2** confirmó `B2`, `B3`, `B4`, `B5`, `B7`, `B8` y `commit-guard.sh` en **PASS**, y reportó 4 huecos residuales puntuales (`D1` redirección sin espacio, `D2` `sed --in-place`, `D3` `awk` en read-only, `D4` crash de scanner en `--ci`) — **todos corregidos con tests de regresión** (`hooks/pre-tool-guard.py`, `hooks/sync_hooks.py`, `scripts/run-devsecops-scan.sh`, `tests/test_hooks.sh`, `tests/test_devsecops.sh`).
- **Activación y cierre de `v2.6` (aprobado por humano):**
  - Hooks `PreToolUse` activados en vivo vía `ai-workflow sync-links --with-hooks` (`~/.gemini/config/hooks.json` y `~/.claude/settings.json` actualizados con backup y Orca preservado byte-idénticamente).
  - Docs de planificación (`docs/adr/0002..0006`, `docs/roadmap/`, `specs/001..013`) verificados con `secret_scan.py` (0 hallazgos) y commiteados.
- **Siguiente paso:**
  1. Iniciar **Release `v2.7`** (`specs/004-brownfield-entry-modes` y `specs/005-testing-threat-modeling-and-evals`): Spec-Challenge cross-vendor → `Status: Approved` → TDD.

### Sesión 6 — `2026-11-27`
- **Release `v2.7` completada y auditada cross-vendor (Claude Opus):**
  - **Spec-Challenge (Rondas 1 y 2):** Elevadas `004` y `005` a `Tier 3` con `Surfaces:`, `handoff.md`, contrato de `--runner-cmd`/`--record`, symlink/path-traversal guards (`S4.5`), unificación `ai-workflow init → project-bootstrap`, y `AI_WORKFLOW_PLUGIN_DIR`. Aprobadas explícitamente por humano (`Status: Approved`).
  - **Implementación TDD (10 slices atómicos `ef04b9f..d099505`, todos `<= 341` líneas):**
    - `specs/004`: `bin/lib/detect_mode.py`, `bin/project-bootstrap` (`--dry-run` cero escrituras, `--mode`, `--yes`, `--force` backup, symlink/realpath exit `6`), `prompts/architect/reverse-spec.md`, `prompts/reviewer/health-audit.md`, `templates-optional/entry-modes/**`, `GLOSSARY.md`, `ai-workflow init` unificado, `tests/test_entry_modes.sh`.
    - `specs/005`: `prompts/architect/threat-model-stride.md`, `templates-optional/architect/{threat-model-stride,architecture-c4}.md`, `plugins/sdlc-studio/skills/sdlc-testing-strategy/SKILL.md` (`<= 40` L) + `plugin.json` `v2.7.0` + `sync-links`, 15 golden cases en `evals/prompts/`, `bin/lib/prompt_eval.py`, `ai-workflow prompts eval` y 2-strike en `prompts review`, `tests/test_prompt_evals.sh`.
  - **Adversarial Diff Review cross-vendor (`7952e70..HEAD`):** **0 Blocking**, todos los criterios `S4.1`–`S4.5` y `S5.1`–`S5.4` **PASS**. Endurecidos los 6 hallazgos Important (`I1`–`I6`) + menores (`M2`, `M4`, `M5`, `M6`, `M7`, `M8`): runner exit code fail-closed (`exit 5`), guard `pinned != current` en `--record`, marcador `mnm_fail` en `prompts review`, tests aislados con `AI_WORKFLOW_ROOT`, lectura acotada anti-symlink/FIFO en `detect_mode.py`, y `mktemp -d` para backups `--force`.
- **Siguiente paso:**
  1. Iniciar **Release `v3.0`** (`specs/007-packs-and-profiles`, `specs/008-devops-ci-containers-and-dev-env`, `specs/006` Etapas 2–3, `specs/009-expanded-sdlc-roles`): Spec-Challenge cross-vendor → `Status: Approved` → TDD.

### Sesión 7 — `2026-11-27`
- **Release `v3.0` Wave 1 (`specs/007` + `specs/008`) completada, auditada cross-vendor y endurecida:**
  - **Spec-Challenge (Rondas 1 y 2):** Resueltos todos los blockers (`B1`–`B5`, `R2-B1`) e importantes (`I1`–`I9`, `R2-I1`–`R2-I5`): modelo de destinos namespaced sin colisiones (`docker/<lang>.Dockerfile`, `.devcontainer/<lang>/devcontainer.json`), `VERSION` (`3.0.0`), `ai-workflow upgrade` con SHA-256 `[MANUAL-MERGE]` y baseline `2.x-legacy`, skills de pack copiados (portables), y `sdlc-devops-and-ci` pack-scoped (`+0` skills globales). Aprobadas por humano (`Status: Approved`).
  - **Implementación TDD (10 slices `c9dfc13..dc138b3`, todos `<= 383` líneas):**
    - `specs/007`: `VERSION`, `CHANGELOG.md`, 10 packs (`core`, Wave 1 `lang-python`/`lang-ts`/`api`/`web`, Wave 2 `lang-go`/`mobile`/`lang-java`/`data`/`ai-app`), `bin/lib/detect_packs.py`, `bin/lib/upgrade.py`, `ai-workflow upgrade`, `--packs`/`--task-runner`/`--ci-provider` en `project-bootstrap`, `--packs` en `validate_schemas.py`, `tests/test_packs_upgrade.sh`.
    - `specs/008`: 2 devcontainers strict JSON, 4 Dockerfiles multi-stage hardened + `.dockerignore`, `prompts/reviewer/devops-container-review.md`, GitHub Actions 9-stage SHA-pinned + GitLab CI 9-stage, `release-please`, `packs/core/skills/sdlc-devops-and-ci/SKILL.md`, `tests/test_devops_templates.sh`.
  - **Adversarial Diff Review cross-vendor (`a6f560d..dc138b3`) & Fixes:**
    - `B-1` cerrado: 8 digests OCI reales obtenidos en vivo desde Docker Hub, GCR y MCR (`python:3.12-slim`, `node:22-alpine`, `golang:1.23-alpine`, `distroless/static-debian12:nonroot`, `eclipse-temurin:21-jdk/jre-alpine`, `devcontainers/python:3.12`, `devcontainers/typescript-node:22`).
    - `I-1`–`I-6` cerrados: preservación de claves custom + validación estricta de campos en `upgrade.py`, Kahn topological sort en `detect_packs.py`, regex de secretos `(?<![A-Za-z])`, checks de `privileged`/`capAdd`/`mounts` en devcontainer, `when: manual` + `allow_failure: false` dentro de `rules:` en GitLab CI, `persist-credentials: false` en GHA, y `0644` en manifests.
- **Siguiente paso:**
  1. Iniciar **Release `v3.0` Wave 2** (`specs/006` Etapas 2–3 y `specs/009-expanded-sdlc-roles`): Spec-Challenge cross-vendor → `Status: Approved` → TDD.

### Sesión 7 — `2026-11-27`
- **Release `v3.0` Wave 1 (`specs/007` + `specs/008`) completada, auditada cross-vendor y endurecida:**
  - **Spec-Challenge (Rondas 1 y 2, Claude Code):** Resuelto modelo namespaced sin colisiones (`docker/<lang>.Dockerfile`, `.devcontainer/<lang>/`), contrato completo de `ai-workflow upgrade` (`VERSION`, `2.x-legacy`, SHA-256 `[MANUAL-MERGE]`, `exit 4/6/9`), orden determinista por `kind` + topológico, skills de pack copiados (portables, `+0` footprint global), y tests 100% offline. Aprobadas por humano (`Status: Approved`).
  - **Implementación TDD (10 slices atómicos `c9dfc13..dc138b3`, todos `<= 383` líneas):**
    - `specs/007`: `VERSION` (`3.0.0`), `CHANGELOG.md`, 10 packs (`core`, Wave 1 `lang-python`/`lang-ts`/`api`/`web`, Wave 2 `lang-go`/`mobile`/`lang-java`/`data`/`ai-app`), `bin/lib/detect_packs.py`, `bin/lib/upgrade.py`, `ai-workflow upgrade`, `.ai-workflow.yml`, `tests/test_packs_upgrade.sh`.
    - `specs/008`: `.editorconfig`, 2 devcontainers strict JSON, 4 Dockerfiles multi-stage hardened + `.dockerignore`, GitHub Actions + GitLab CI de 9 etapas, `release-please`, `packs/core/skills/sdlc-devops-and-ci/SKILL.md`, `prompts/reviewer/devops-container-review.md`, `tests/test_devops_templates.sh`.
  - **Adversarial Diff Review cross-vendor (`a6f560d..HEAD`):** Detectó `B-1` (digests placeholder) + `I-1`..`I-6` — **todos corregidos**:
    - `B-1`: 8 digests OCI reales y verificados en vivo contra Docker Hub, GCR y MCR (`python:3.12-slim`, `node:22-alpine`, `golang:1.23-alpine`, `distroless/static-debian12:nonroot`, `eclipse-temurin:21-{jdk,jre}-alpine`, `devcontainers/{python:3.12,typescript-node:22}`).
    - `I-1`–`I-6`: preservación de claves custom en `.ai-workflow.yml` + validación estricta (`exit 4`), Kahn topological sort en `detect_packs.py`, regex de secretos `(?<![A-Za-z])` + checks de `privileged`/`capAdd`/`mounts` en devcontainers, y `when: manual` + `allow_failure: false` dentro de `rules:` en GitLab CI.
- **Siguiente paso:**
  1. **Release `v3.0` Wave 2** (`specs/006` Etapas 2–3 y `specs/009-expanded-sdlc-roles`): Spec-Challenge cross-vendor → `Status: Approved` → TDD.

### Sesión 8 — `2026-11-28`
- **Release `v3.0` Wave 2 (`specs/006b-devsecops-stages-2-3` + `specs/009-expanded-sdlc-roles`) completada, auditada cross-vendor y endurecida:**
  - **Spec-Challenge (Rondas 1 y 2, Claude Code):** Creada `006b` independiente (sin reabrir `006` de v2.6), ruteo CI vía `make sbom`/`make sign`, contrato Stage 3 (`--image` `MUTABLE_REF`, `--preview-url` `INVALID_PREVIEW_URL`), rol `ux` read-only (`prompts/ux/a11y-audit.md`), piso inmutable `reviewer`/`architect` en `ai-delegate`, y `<untrusted_data>` delimiter guard. Aprobadas por humano (`Status: Approved`).
  - **Implementación TDD (7 slices atómicos `c78ff2a..268df24`, todos `<= 337` líneas):**
    - `006b`: `scripts/validate_sbom.py`, `scripts/run-devsecops-scan.sh` Stages 2–3, fix de claves `with:` duplicadas en `ci.yml` + `UniqueKeyLoader`, `id_tokens:` en GitLab CI, `make sbom`/`make sign`.
    - `009`: `prompts/product/brief.md`, `prompts/ux/a11y-audit.md`, `product-brief.md` (JTBD/RICE/MoSCoW), `Product Brief:` en `spec.md`, WCAG 2.2 AA/`axe-core`, `policies/role-permissions.json`, `policies/mcp-allowlist.json`, `bin/ai-delegate` (`python3 -I -B` + piso bash inmutable + `--untrusted-file`), `doctor --global` (`D-01`/`D-01-PIN`), `policies/**` en `AGENTS.md`, `tests/test_agent_security.sh`.
  - **Adversarial Diff Review cross-vendor (`9425e7c..268df24`):** Detectó `B1` (trivy silencioso en `--ci`), `B2` (CWD `json.py` hijack antes del piso), `B3` (validación de esquema de todos los roles en runtime), `I1` (fixture duplicado real + `UniqueKeyLoader` en GitLab), `I2` (parseo JSON de `D-01` WARN), `I4`/`M1`/`M4`/`M5` — **todos cerrados con tests de regresión**.
- **Siguiente paso:**
  1. **Release `v3.x`** (`specs/010-cloud-iac-and-finops`, `specs/011-observability-sre-and-performance`, `specs/012-api-data-docs-and-lifecycle`, `specs/013-workflow-telemetry-and-context-guard`).

### Sesión 9 — `2026-11-28`
- **Release `v3.x` Wave 1 (`specs/010-cloud-iac-and-finops` + `specs/011-observability-sre-and-performance`) completada, auditada cross-vendor y endurecida:**
  - **Spec-Challenge (Rondas 1 y 2, Claude Code):** Resueltos `B1`–`B5`, `I1`–`I7`, `M1`–`M4` y `R2-B1`/`R2-B2` (`Surfaces:`, `handoff.md`, narrowing seguro del hook, `OQ-2` local-first, `TBT <= 200ms` en Lighthouse CI, redirección stdin `node --input-type=module --check < file`, assets 100% pack-scoped). Aprobadas por humano (`Status: Approved`).
  - **Implementación TDD (6 slices atómicos `a57feb2..101a9c4`, todos `<= 267` líneas):**
    - `010`: `hooks/pre-tool-guard.py` (patch aplicado por humano respetando autoprotección), `packs/infra` (`pack.json`, OpenTofu local-first, Checkov, OPA Rego, `sdlc-cloud-iac` skill, `cloud-readiness-checklist.md`, dual-CI OIDC drift/Infracost), `prompts/reviewer/cloud-iac-audit.md`, `helm/**` en `templates/AGENTS.md`, `tests/test_infra_pack.sh`.
    - `011`: `packs/api/files/docs/{sre/*,health-logging-contract.md}`, 4 guías OTel OTLP (`lang-{python,ts,go,java}`), `perf/smoke-load.js` (`k6`), `perf/lighthouserc.json`, `prompts/reviewer/perf-sre-review.md`, puntero en `sdlc-release-and-observability/SKILL.md`, `tests/test_sre_perf.sh`.
  - **Adversarial Diff Review cross-vendor (`cbbe19d..f3cc2e0`) & Fixes (`267764b`, `e7bc929`):**
    - `B1`–`B2` cerrados (patch aplicado por humano): narrowing whole-command en `pre-tool-guard.py`, `git` restringido a `git commit` plano, guard contra `$(`/backticks, prefijo `python*` + `source`/`.`/`busybox`/`node`/`fish`, y 11 tests de regresión validando `deny` + `IAC_APPLY_FORBIDDEN`.
    - `B3`–`B5` cerrados: `opentofu/setup-opentofu@9d84900...` (SHA real) + `tofu init -input=false` + `exit 1` si falta `tofu`, GitLab `entrypoint: [""]`, OPA v1 (`import rego.v1`, `deny contains msg if`, `json.unmarshal`), `state_passphrase` en `variables.tf`, `aggregationMethod: median-run`.
- **Siguiente paso:**
  1. **Release `v3.x` Wave 2** (`specs/012-api-data-docs-and-lifecycle` y `specs/013-workflow-telemetry-and-context-guard`): Spec-Challenge cross-vendor → `Status: Approved` → TDD.

### Sesión 10 — `2026-11-28`
- **Release `v3.x` Wave 2 (`specs/012-api-data-docs-and-lifecycle` + `specs/013-workflow-telemetry-and-context-guard`) completada, auditada cross-vendor y endurecida — CIERRE TOTAL DEL ROADMAP `v2.5 → v3.x`:**
  - **Spec-Challenge (Rondas 1 y 2, Claude Code):** Resueltos `B1`–`B8`, `I1`–`I6`, `M1`–`M3`, `N1`/`N2`, `I-A`–`I-D` (`013` elevado a `Tier 3`, `P-06` dual-agent excluyendo `marketplaces/`, `verify_budgets.py` duro solo en bytes, telemetría cerrada 12 claves con `fcntl.flock` + `os.replace`, `S13.4` snapshot en `run_all.sh`, `oasdiff/oasdiff-action@533dbf3...` SHA real, `adversarial-diff-review@v2` `Documentation DoD`). Aprobadas por humano (`Status: Approved`).
  - **Implementación TDD (6 slices atómicos `549703e..ea62876`, todos `<= 318` líneas):**
    - `012`: `packs/api/files/ci/openapi-diff.yml`, `api-contract-checklist.md` extendido, `api-versioning-sunset.md`, `packs/data/files/docs/{db-migration-plan,backup-restore-drill,data-privacy-matrix}.md`, `packs/core/files/docs/{tutorials,how-to,reference,explanation}/index.md`, `maintenance-cadence.md`, `decommission-checklist.md`, `templates/README.md`, `prompts/reviewer/data-migration-review.md`, `prompts/reviewer/adversarial-diff-review.md` `v2` (`Documentation DoD`), `tests/test_lifecycle_templates.sh`.
    - `013`: `policies/context-budgets.json`, `bin/lib/doctor.py` `P-06` dual-agent, `bin/lib/telemetry.py`, `bin/lib/metrics.py`, `bin/ai-delegate` (`--tier`/`--findings`), `bin/ai-workflow metrics`, `tests/test_telemetry_budgets.sh`, `tests/run_all.sh` (`S13.4`).
  - **Adversarial Diff Review cross-vendor (`bf5b03d..ea62876`) & Fixes:** Todos `S12.1`–`S12.4` y `S13.1`–`S13.4` **PASS**. Cerrados los 2 blockers (`B1`: resolución canónica vía `git rev-parse --git-common-dir` en `telemetry.py` y `metrics.py` con test E2E desde subdirectorio; `B2`: `metrics` documentado en `ai-workflow help`), más endurecimientos (`%(*authordate)` en tags anotados, guard de tipos y overflow en `metrics.py`, hash `git diff` en `S13.4`, `AI_WORKFLOW_TELEMETRY=off` en `test_t2_ai_delegate.sh` y entrada `CHANGELOG.md` `3.1.0`).

---

## Definition of Done (§9 de `SOURCE-PROMPT.md`)

- [x] `00-baseline.md` con todos los IDs (`P-01..P-09`, `A..E` — 46 IDs) clasificados con evidencia.
- [x] Todo ID `CONFIRMED`/`PARTIAL` cubierto por al menos una spec (verificable en `traceability.md`, 0 sin cubrir).
- [x] Cada spec tiene criterios `S#` falsificables, Tier, impacto en presupuesto (`+0` B), riesgos y rollback.
- [x] Ninguna release proyecta superar `200` líneas / `24 KB` (ni el tope real de `10 KB` total) en reglas globales.
- [x] Los 5 ADRs de decisiones estructurales están en `Proposed`.
- [x] El autochequeo adversarial está documentado (`ROADMAP.md` §8).
- [x] No se modificó ningún archivo existente ni se ejecutó ningún comando con efectos secundarios.
- [x] Todo quedó en `Draft`/`Proposed` y la ejecución se detuvo esperando aprobación humana.
