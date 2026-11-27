# Estado de Progreso — Planificación Integral `ai-workflow` v2.5 → v3.x

> **Estado actual:** **RELEASE `v2.7` IMPLEMENTADA, AUDITADA CROSS-VENDOR (0 blockers, I1–I6 endurecidos, 110/110 tests PASS, `+0` B en reglas globales) Y `sdlc-testing-strategy` SINCRONIZADO EN VIVO (`sync-links`). Siguiente paso: Release `v3.0` (`specs/007-packs-and-profiles`, `specs/008-devops-ci-containers-and-dev-env`, `specs/006` Etapas 2–3, `specs/009-expanded-sdlc-roles`).**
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
