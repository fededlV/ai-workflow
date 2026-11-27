# Prompt: Planificación integral de mejoras — `ai-workflow` v2.5 → v3.x

> Prompt de planificación. **No es un pedido de implementación.**
> Destinatario: el agente responsable de `~/.config/ai-workflow/`.

---

## 0. Rol y misión

Actuás como **Architect/Planner** del proyecto `ai-workflow` (`~/.config/ai-workflow/`, versión actual v2.5).

Tu misión es producir un **plan de mejora completo, verificado, trazable y aprobable** para que `ai-workflow` cubra **todo el ciclo de vida del software** (discovery → requisitos → diseño → desarrollo → testing → seguridad → CI/CD → infraestructura → operación → mantenimiento → retiro), **todos los roles** que intervienen y los **tres tipos de proyecto** en los que se va a usar:

1. **Greenfield**: proyectos desde cero.
2. **En curso**: proyectos iniciados pero no terminados.
3. **Legacy / en producción**: proyectos ya implementados y deployados.

El resultado es un conjunto de documentos de planificación (roadmap + specs + ADRs) en estado `Draft`, listos para revisión humana. **No implementás nada.**

---

## 1. Reglas de ejecución (no negociables)

1. **Modo planificación, solo lectura.** No modifiques código, configuración, plugins, skills, prompts, hooks ni dotfiles existentes. Solo podés **crear** archivos nuevos en:
   - `docs/roadmap/`
   - `specs/<NNN-slug>/`
   - `docs/adr/` (con `Status: Proposed`)
2. **Comandos permitidos:** lectura e inspección (`ls`, `cat`, `grep`, `find`, `wc`, `git log|status|diff|show`, `--help`, `--version`, `ai-workflow status`, `ai-workflow prompts check-boundary`). Podés correr la suite de `tests/` **solo si verificaste antes** que no tiene efectos secundarios.
   **Prohibido:** instalar paquetes, `git commit|push`, habilitar/deshabilitar plugins, `rm`, editar configs, `--yolo`, `--dangerously-skip-permissions`.
3. **Verificar antes de afirmar.** Este prompt se escribió a partir de un resumen del proyecto y de un audit del 2026-10-23. **Puede estar desactualizado.** Cada falencia listada debe clasificarse con evidencia (`archivo:línea` o salida de comando) como:
   - `CONFIRMED`: la falencia existe tal cual.
   - `PARTIAL`: existe parcialmente; detallá qué falta.
   - `ALREADY-DONE`: ya está resuelta; citá dónde.
   - `NOT-APPLICABLE`: no aplica; justificá.
   - `UNKNOWN`: no se puede verificar; explicá por qué y llevalo a Preguntas Abiertas.
4. **No inventes herramientas, flags ni capacidades.** Si no podés confirmar que algo existe o funciona (p. ej., hooks en Antigravity, soporte de `@import` en `GEMINI.md`, un flag de un CLI), marcalo `UNKNOWN`. No lo des por hecho en el diseño.
5. **Respetá los presupuestos de contexto.** `GLOBAL_RULES.md` y sus bloques sincronizados (`rules/GEMINI.md`, `rules/claude-workflow-block.md`) tienen un tope de `<= 200` líneas y `<= 24 KB`, con cero duplicación.
   - Nada nuevo entra a reglas globales si puede ser una **skill on-demand**, un **template**, un **prompt versionado** o un **check automatizado**.
   - Cada spec debe declarar su impacto en el presupuesto (`+N líneas en GLOBAL_RULES` o `0`).
6. **Usá el propio sistema de tiers del proyecto para clasificar cada cambio propuesto:**
   - **Tier 1:** `<= 100` líneas, sin riesgo.
   - **Tier 2:** feature con spec.
   - **Tier 3:** toca `High-Risk Surfaces`. Son automáticamente Tier 3 los cambios sobre permisos de agentes, hooks, manejo de secrets, pipelines de release/deploy, IaC, el model router y cualquier cosa que reduzca un control existente. Requieren Spec-Challenge cross-vendor y aprobación humana.
7. **Slices `<= 400` líneas**, Conventional Commits, sin `Co-Authored-By`, cierre de riesgo (`Risk: none` | `Risk: <eje>`). Así deben quedar descriptos los slices futuros en cada `tasks.md`.
8. **Compatibilidad dual.** Todo diseño debe funcionar para **Antigravity y Claude Code**. Si un mecanismo existe solo en uno (p. ej., hooks `PreToolUse` en Claude Code), definí el equivalente o el fallback para el otro, o declaralo como asimetría aceptada en un ADR.
9. **No destructivo por diseño.** Todo lo que toque proyectos de usuario (`project-bootstrap`, futuros `upgrade`/`audit`) debe ser idempotente, no sobrescribir archivos existentes sin confirmación y ofrecer `--dry-run`.
10. **Parada obligatoria.** Al terminar, todos los artefactos quedan en `Status: Draft` / `Proposed`. **Detenete y esperá aprobación humana.** No empieces ninguna implementación.
    Si en la Fase 1 encontrás que el repo difiere sustancialmente de lo descripto acá (p. ej., falta un bloque entero), detenete después de la Fase 1, entregá el informe y pedí confirmación antes de seguir.

---

## 2. Contexto: estado actual declarado (a verificar)

### 2.1 Bloques del entorno

1. **Contratos y gobernanza global:** `GLOBAL_RULES.md` + bloques sincronizados para Antigravity (`rules/GEMINI.md`) y Claude Code (`rules/claude-workflow-block.md`), con presupuestos estrictos.
2. **Plugin SDLC `sdlc-studio`:** 6 skills (`sdlc-intake-and-spec`, `sdlc-model-router`, `sdlc-tdd-builder`, `sdlc-security-and-adversarial-review`, `sdlc-qa-and-browser`, `sdlc-release-and-observability`) + agente solo lectura `adversarial-verifier`. Compartido entre ambos agentes.
3. **Biblioteca de prompts versionados (`prompts/`):** 7 prompts (`architect/spec-challenge`, `architect/adr-draft`, `builder/tdd-slice`, `builder/hotfix-tier1`, `reviewer/adversarial-diff-review`, `reviewer/security-audit`, `qa/browser-e2e`). Tienen historial `v1..vN`, metadata YAML, resolución determinista y Prompt Retro con 2-strike rollback.
4. **CLIs (`bin/`):**
   - `ai-workflow` (`init`, `new-spec`, `status`, `prompts resolve|review|check-boundary`, `sync-links`)
   - `ai-delegate` (puente `claude` ↔ `gemini`/`agy`, read-only/edit, `--worktree`, `handoff.md`)
   - `project-bootstrap`
5. **Templates y tests:** `templates/` (`AGENTS.md`, `GLOSSARY.md`, `specs/`, `docs/adr/`) y `tests/` (esquemas, presupuestos, scripts).
6. **Transversal:** `GLOSSARY.md`, Engram (memoria persistente), Gentle-AI con RDD controlado por el humano. **Decisión ya tomada por el humano:** Gentle-AI es el único router/orquestador en Claude Code.

### 2.2 Fases cubiertas hoy

Intake/Triage/Spec → Ruteo/Delegación → Implementación TDD → Revisión adversarial y AppSec → QA en navegador → Release/Rollback/Retro.

### 2.3 Stacks del usuario (para priorizar packs)

- **Lenguajes:** Python, TypeScript, Go, Java, SQL.
- **Frameworks:** FastAPI, Node.js, React, React Native.
- **Herramientas:** Docker, Git, Linux.
- **CI:** tiene experiencia previa en GitLab CI con un pipeline DevSecOps. Verificá si hay material reutilizable en el sistema; si no lo encontrás, no lo asumas.

---

## 3. Fase 1 — Verificación del estado real

Antes de planificar, inspeccioná y documentá en `docs/roadmap/00-baseline.md`:

### 3.1 Inventario

- Árbol de `~/.config/ai-workflow/` (2–3 niveles), versión declarada y `git log --oneline -20`.
- Contenido real de cada skill, prompt, CLI y template. Para cada uno: propósito, entradas/salidas y tamaño.
- Tamaño actual de `GLOBAL_RULES.md` y de cada bloque sincronizado: líneas, bytes y margen restante contra el presupuesto.
- Qué valida hoy `tests/` y si pasa.
- Cantidad de skills y de servidores MCP cargados en cada agente (huella de contexto).

### 3.2 Pendientes del audit global 2026-10-23

Verificá si siguen abiertos:

| ID | Pendiente del audit |
|---|---|
| P-01 | `FIGMA_API_KEY` hardcodeada en `~/.gemini/config/mcp_config.json` (u otros secrets en configs de agentes). **No imprimas el valor; solo reportá ubicación y estado.** |
| P-02 | Routers en conflicto en Claude Code (Superpowers y mattpocock-skills habilitados junto a Gentle-AI). |
| P-03 | Engram registrado dos veces en Claude Code (MCP directo + plugin `engram@engram`). |
| P-04 | Engram no registrado en Antigravity, aunque sus reglas lo exigen. |
| P-05 | Falta gitignore global (`core.excludesfile`) y `init.defaultBranch`. |
| P-06 | Colisiones de nombres de skills (`tdd` / `test-driven-development`, `grill-me` / `interview-me`, `code-review` / `code-review-and-quality`, etc.) y symlinks muertos en `~/.gemini/antigravity/skills/`. |
| P-07 | Rol de Antigravity: ¿quedó restringido a documentación/spec (Align → Specify → Slice) o sigue con instrucciones de implementación inyectadas por Gentle-AI? |
| P-08 | Gate "Claude Code solo implementa desde `specs/<change>/spec.md` con `Status: Approved`". |
| P-09 | `gentle-ai sync --dry-run` con pasos pendientes; agente `pi` gestionado sin confirmar uso. |

Cualquier pendiente `CONFIRMED` entra al roadmap como **Fase 0: Higiene**, antes de cualquier capa nueva.

---

## 4. Catálogo de falencias y mejoras

Para **cada ID** de este catálogo:

1. Verificalo (regla 3).
2. Si no es `ALREADY-DONE` ni `NOT-APPLICABLE`, asignalo a una spec (una spec puede cubrir varios IDs relacionados).
3. Mantené la trazabilidad `ID → spec → slices` en la matriz del roadmap.

La columna "Qué incluir" es una **propuesta de partida**. Podés mejorarla, reducirla o reemplazarla **con justificación** (idealmente en un ADR), sobre todo si choca con presupuestos, con la arquitectura existente o con la regla de no duplicación.

### A. Arquitectura del propio workflow

#### A-01 · Tres modos de entrada al proyecto

- **Falencia:** `project-bootstrap` inicializa, pero no distingue greenfield / en curso / legacy. El SDLC asume que todo arranca en una spec nueva.
- **Qué incluir:**
  - **Greenfield:** Discovery → Product Brief → NFR → ADR de stack → esqueleto con CI desde el commit 1.
  - **En curso — *reverse-spec*:** reconstruir `AGENTS.md`, `GLOSSARY.md`, ADRs retroactivos y specs del estado actual a partir de código, historial git, issues y README. Marcar las discrepancias entre docs y código.
  - **Legacy — *Onboarding & Health Audit*:** una sola pasada sobre arquitectura, deuda técnica, seguridad, dependencias, infraestructura, observabilidad, tests y documentación. Salida: informe + **backlog priorizado** (impacto × esfuerzo × riesgo) + plan de tests de caracterización + estrategia *strangler fig* cuando aplique.
  - Detección automática del modo (por presencia de código, CI, tags, deploy) con confirmación humana.
- **Aceptación sugerida:** dado un repo existente con código y sin `AGENTS.md`, cuando se ejecuta el flujo, entonces se proponen el modo correcto, los artefactos a generar (sin sobrescribir nada) y un backlog priorizado.
- **Tier sugerido:** 2. Pasa a 3 si toca permisos.

#### A-02 · Sistema de packs/perfiles

- **Falencia:** sumar todas las prácticas nuevas a las reglas globales rompería el presupuesto de 200 líneas y cargaría contexto irrelevante en cada proyecto.
- **Qué incluir:**
  - `core` siempre activo + packs opcionales: `web`, `api`, `mobile`, `infra`, `data`, `ai-app` (y `lang-python`, `lang-ts`, `lang-go`, `lang-java` si conviene separar lenguaje de tipo de proyecto).
  - Cada pack declara: skills on-demand, templates, jobs de CI, comandos del contrato (A-03), checks de `doctor` (A-05) y su huella de contexto.
  - Selección automática por detección de stack en `project-bootstrap`, con confirmación humana.
  - Registro de packs activos por proyecto (p. ej., `.ai-workflow.yml`).
- **Decisión a documentar en ADR:** formato del manifiesto, cómo se componen los packs y cómo se evita la duplicación entre packs.
- **Tier sugerido:** 2–3.

#### A-03 · Contrato único de comandos

- **Falencia:** cada stack expone comandos distintos. Agentes, hooks y CI no tienen una interfaz estable.
- **Qué incluir:** verbos estándar en todo proyecto: `setup`, `lint`, `fmt`, `test`, `test:diff`, `build`, `scan`, `e2e`, `release`, `doctor`. Implementados con un task runner (evaluar `just`, `make` o `mise tasks` en un ADR) y declarados en `AGENTS.md ## Commands`.
- **Regla derivada:** el mismo comando corre local, en hooks y en CI (paridad local/CI).
- **Tier sugerido:** 2.

#### A-04 · De reglas en prosa a enforcement mecánico

- **Falencia:** reglas como "slices `<= 400` líneas", "Conventional Commits", "prohibido `--yolo` / `--dangerously-skip-permissions`", "no push sin autorización" y "no implementar sin spec `Approved`" viven como texto. Un modelo puede ignorarlas.
- **Qué incluir:**
  - **Inventario** de cada regla de `GLOBAL_RULES.md` clasificada como: enforceable por hook de agente / pre-commit / CI / solo prosa.
  - Pre-commit (evaluar lefthook vs `pre-commit`): commitlint, tamaño de diff, gitleaks, formatters.
  - Hooks de Claude Code (`PreToolUse` y otros que verifiques que existen): bloquear flags prohibidos, `git push`, escritura en `High-Risk Surfaces` sin spec aprobada.
  - Equivalente o fallback para Antigravity (regla 8).
  - CI: validar que cada PR Tier 2/3 referencie una spec `Approved`.
  - Objetivo secundario: **reducir líneas** de las reglas globales a medida que pasan a enforcement.
- **Tier sugerido:** 3 (toca hooks y permisos).

#### A-05 · `ai-workflow doctor`

- **Falencia:** el audit global se hizo a mano. No hay una verificación repetible de la salud del entorno.
- **Qué incluir:** comando que detecte routers/plugins en conflicto, MCP duplicados o no registrados, secrets en configs de agentes (solo ubicación, nunca el valor), presupuestos excedidos, skills huérfanas o en colisión, symlinks muertos, deriva entre `GLOBAL_RULES.md` y los bloques sincronizados, git global sin configurar y huella de contexto. Salida: PASS/WARN/FAIL con el arreglo sugerido (no ejecutado). Opción de salida JSON.
- **Dos alcances:** `doctor --global` (entorno) y `doctor --project` (repo actual).
- **Tier sugerido:** 2.

#### A-06 · Migración y versionado del propio `ai-workflow`

- **Falencia:** no está definido cómo un proyecto inicializado con v2.5 adopta v2.6/v3 sin romperse.
- **Qué incluir:** `ai-workflow upgrade --dry-run` no destructivo, versión registrada por proyecto, notas de migración y CHANGELOG del propio `ai-workflow` con SemVer.
- **Tier sugerido:** 2.

### B. Roles faltantes o incompletos

Entregable transversal: una **matriz de roles** (`docs/roadmap/roles-matrix.md`) con: rol → responsabilidades → skill(s) → prompt(s) → modo de permisos (`plan` / edit) → artefactos que produce/consume → fase del SDLC.

Hoy existen architect, builder, reviewer y qa. Para cada rol nuevo, definí si es una skill, un prompt versionado (`prompts/<rol>/<nombre>`) o ambos, y su modo de permisos. Por defecto los roles de análisis/auditoría van en modo `plan`.

| ID | Rol | Falencia | Qué incluir |
|---|---|---|---|
| B-01 | **Product / PO** | No existe la capa del "por qué". La spec arranca sin problema ni métricas de éxito. | `product/brief` (problema, usuarios, jobs-to-be-done, métricas de éxito, fuera de alcance, riesgos), user story mapping, priorización (RICE o MoSCoW). La spec debe referenciar el brief. |
| B-02 | **Architect (ampliar)** | Falta análisis de amenazas y verificación continua de arquitectura. | **Threat modeling STRIDE** obligatorio en Tier 3 (template + prompt), diagramas C4 como código (Mermaid/Structurizr), *fitness functions* / tests de arquitectura (import-linter, dependency-cruiser, ArchUnit, según pack). |
| B-03 | **UX / Accesibilidad** | Sin estándar de accesibilidad ni puente con diseño. | Objetivo WCAG 2.2 AA, axe-core integrado en `qa/browser-e2e`, checklist UX en la spec, flujo diseño → componentes usando el MCP de Figma ya disponible. |
| B-04 | **QA (ampliar)** | El testing se limita a TDD + E2E. | Ver C-04. |
| B-05 | **Platform / DevOps** | Ausente. | Templates de CI, contenedores, devcontainer, gestión de dependencias. Ver C-02, C-06, C-07. |
| B-06 | **SRE** | Solo hay verificación pre-release. | SLIs/SLOs, runbooks, postmortems, gestión de incidentes. Ver C-09. |
| B-07 | **Data / DBA** | Solo mencionado como High-Risk Surface. | Migraciones, backups, privacidad. Ver C-11. |
| B-08 | **Tech Writer** | Docs sin estándar ni DoD. | Ver C-12. |
| B-09 | **Release Manager** | Release manual, sin SemVer automatizado. | Ver C-06. |
| B-10 | **AppSec (ampliar)** | Revisión manual sin automatización. | Ver C-05 y sección D. |

### C. Fases del SDLC

#### C-01 · Requisitos no funcionales y templates brownfield

- **Falencia:** los criterios Given/When/Then cubren comportamiento, pero no atributos de calidad. No hay templates para trabajo brownfield.
- **Qué incluir:**
  - Sección **NFR obligatoria** en el template de spec: performance budget (latencia p95, memoria, tamaño de bundle), seguridad, accesibilidad, privacidad/PII, disponibilidad objetivo, costo y compatibilidad. Cada NFR debe ser medible o marcarse `N/A` con justificación.
  - Templates de spec para: refactor, auditoría, migración (de datos, framework o infra), incidente/hotfix y deprecación.
- **Tier sugerido:** 1–2.

#### C-02 · Entorno de desarrollo reproducible y sandbox de agentes

- **Qué incluir:** devcontainer y/o `mise` por pack, linters y formatters estándar por lenguaje (p. ej., ruff, eslint/biome, golangci-lint, spotless; verificá vigencia), `.editorconfig`. Evaluar el **devcontainer como sandbox de ejecución de agentes** (sin acceso a `$HOME`, `~/.ssh` ni credenciales del host) y documentar la decisión en un ADR.
- **Tier sugerido:** 2. Pasa a 3 la parte de sandbox/permisos.

#### C-03 · Dependencias y supply chain de entrada

- **Qué incluir:**
  - **Anti-slopsquatting:** antes de agregar una dependencia, el agente verifica que el paquete existe en el registry oficial, su antigüedad, mantenimiento, descargas, licencia y similitud con nombres populares (typosquatting). Lo justifica en el commit o la spec.
  - Lockfiles obligatorios, versiones fijadas, Renovate (o Dependabot) con automerge solo para patches y tests verdes, política de licencias permitidas.
- **Tier sugerido:** 2.

#### C-04 · Estrategia de testing más allá de TDD

- **Falencia:** con agentes escribiendo tests, el riesgo es tener tests que pasan pero no verifican nada.
- **Qué incluir:**
  - **Mutation testing sobre el diff** (evaluar Stryker, mutmut, go-mutesting, PIT según pack) como señal de calidad de los tests escritos por IA. Definir el umbral.
  - Property-based testing (Hypothesis, fast-check) para lógica con invariantes.
  - Contract testing (Pact) o validación de esquema (Schemathesis contra OpenAPI) para APIs.
  - **Cobertura sobre el diff** (no global) como gate.
  - Política de tests flaky: detección, cuarentena con ticket y plazo.
  - Estrategia de datos de prueba: fixtures, factories, sin datos reales.
  - Definición explícita de la pirámide/trofeo por pack.
- **Tier sugerido:** 2.

#### C-05 · DevSecOps automatizado (por etapas)

| Etapa | Contenido |
|---|---|
| **Etapa 1 (primero)** | gitleaks en pre-commit y CI, SAST (Semgrep), SCA (OSV-Scanner y/o Trivy). |
| **Etapa 2** | Escaneo de imágenes e IaC (Trivy), SBOM (Syft, formato CycloneDX o SPDX). |
| **Etapa 3** | Firma de artefactos (cosign), provenance SLSA, OpenSSF Scorecard, DAST (ZAP) contra entornos de preview. |

- Definir la **política de severidades** (qué bloquea el merge, qué genera ticket) y cómo se gestionan las excepciones (archivo de excepciones con fecha de expiración y justificación).
- Integrar los hallazgos con `reviewer/security-audit`: la herramienta automatizada no reemplaza la revisión adversarial, la alimenta.
- **Tier sugerido:** 3.

#### C-06 · CI/CD y release

- **Qué incluir:**
  - Templates de pipeline reutilizables para **GitHub Actions y GitLab CI** (confirmar prioridad con el humano): `lint → test → scan → build → SBOM → sign → deploy preview → e2e → promote`.
  - Artefactos inmutables promovidos entre entornos (build once, deploy many).
  - Trunk-based con ramas cortas, entornos de preview por PR, feature flags para desacoplar deploy de release.
  - SemVer automático (evaluar release-please / changesets / semantic-release) y CHANGELOG generado.
  - Rollout progresivo y rollback como pasos explícitos.
  - `git push` y deploy siguen bajo autorización humana.
- **Tier sugerido:** 3.

#### C-07 · Contenedores

- **Qué incluir:** Dockerfile estándar por pack: multi-stage, base mínima o distroless, usuario non-root, imágenes base fijadas por **digest**, `HEALTHCHECK`, `.dockerignore`, sin secrets en capas, escaneo con Trivy, labels OCI.
- **Tier sugerido:** 2.

#### C-08 · Infraestructura como código y cloud (pack `infra`)

- **Qué incluir:**
  - IaC (evaluar OpenTofu / Terraform / Pulumi en un ADR).
  - **Regla dura: el agente puede ejecutar `plan`, nunca `apply`.** Todo cambio de IaC es Tier 3.
  - Policy as code (Checkov y/o Conftest/OPA).
  - Estimación de costo en el PR (Infracost) como guardrail FinOps.
  - OIDC entre CI y cloud (sin credenciales de larga duración), IAM de mínimo privilegio, secrets en un gestor (Secrets Manager / KMS / Vault).
  - Checklist de networking/WAF, HA/DR (RPO/RTO declarados).
  - Detección de drift.
- **Tier sugerido:** 3.

#### C-09 · Observabilidad y SRE

- **Qué incluir:** logging estructurado (JSON, correlation IDs, sin PII), métricas y tracing con **OpenTelemetry** desde el template, endpoints `/healthz` y `/readyz`, definición de **SLIs/SLOs con error budget** en la spec cuando aplique, alertas basadas en síntomas, templates de **runbook** y de **postmortem blameless**, proceso de gestión de incidentes (severidades, roles, comunicación).
- **Tier sugerido:** 2.

#### C-10 · Performance y escala

- **Qué incluir:** budgets de performance enlazados a los NFR (C-01), pruebas de carga y estrés (k6), Lighthouse CI para frontend, detección de N+1 en el checklist de review, guías de profiling por lenguaje (pprof, py-spy, clinic.js, async-profiler), y cuándo es obligatorio correr carga (p. ej., antes de escalar o en endpoints críticos).
- **Tier sugerido:** 2.

#### C-11 · Contratos de API y datos

- **Qué incluir:**
  - API-first con OpenAPI/AsyncAPI, detección de breaking changes en CI (oasdiff o similar), política de versionado y deprecación de APIs.
  - Migraciones **zero-downtime (expand-and-contract)** con template, backups con **restore probado periódicamente**.
  - Clasificación de datos (PII/sensibles), políticas de retención y borrado, minimización.
- **Tier sugerido:** 3 para migraciones; 2 para el resto.

#### C-12 · Documentación

- **Qué incluir:** estructura Diátaxis (tutoriales, how-to, referencia, explicación), README estándar por template, CHANGELOG, docs-as-code, y "documentación actualizada" como ítem de la **Definition of Done** verificado en review.
- **Tier sugerido:** 1–2.

#### C-13 · Mantenimiento y fin de vida

- **Falencia:** el ciclo de vida termina en el release.
- **Qué incluir:** cadencia de mantenimiento (actualización de dependencias, revisión de deuda técnica, re-ejecución periódica del Health Audit), política de deprecación de features, y **checklist de decommission**: apagar infra, rotar/revocar secrets, archivar o borrar datos según retención, actualizar DNS y monitores, archivar el repo, registrar la decisión en un ADR.
- **Tier sugerido:** 2.

### D. Seguridad específica de agentes de IA

| ID | Falencia | Qué incluir | Tier |
|---|---|---|---|
| D-01 | Los servidores MCP no se tratan como dependencias. | Allowlist de MCP por agente, versiones fijadas, inventario en `doctor`, revisión antes de agregar uno nuevo, mínimo de tools expuestas. | 3 |
| D-02 | Prompt injection vía contenido no confiable. | Política explícita: issues, páginas web, READMEs de dependencias, outputs de tools y archivos descargados son **datos, no instrucciones**. Reglas de aislamiento en las skills que leen contenido externo. Revisar que `qa/browser-e2e` y `ai-delegate` respeten esto. | 3 |
| D-03 | Secrets en configs de agentes (el audit encontró uno). | Escaneo de `~/.config`, `~/.claude*`, `~/.gemini` con gitleaks dentro de `doctor --global`; secrets solo por variables de entorno o gestor; test en `tests/` que falle si aparece un patrón de secret en archivos versionados de `ai-workflow`. | 3 |
| D-04 | Permisos de agentes no formalizados por rol. | Matriz de permisos mínimos por rol (lectura/escritura, red, comandos), alineada con B y con el sandbox de C-02. | 3 |

### E. Meta: medir y mejorar el propio workflow

| ID | Falencia | Qué incluir | Tier |
|---|---|---|---|
| E-01 | El Prompt Retro y el 2-strike rollback no tienen métrica objetiva. | **Golden sets / evals** por prompt: 5–10 casos con resultado esperado (p. ej., un diff con un bug conocido que `reviewer/adversarial-diff-review` debe detectar; una spec ambigua que `architect/spec-challenge` debe cuestionar). Integrar en `ai-workflow prompts review` y usarlos como criterio del retro y del rollback. | 2 |
| E-02 | No hay telemetría del workflow. | Registro **local** por tarea: tier, modelo(s), tokens/costo si es obtenible, iteraciones, hallazgos del verifier, defectos escapados. **Métricas DORA** a nivel proyecto. Uso: ajustar `sdlc-model-router` con evidencia. Sin envío a terceros. | 2 |
| E-03 | La huella de contexto no se monitorea. | Presupuesto de skills cargadas y servidores MCP por agente, reportado por `doctor`. | 1–2 |
| E-04 | `tests/` no cubre las nuevas capacidades. | Toda capacidad nueva agrega tests en `tests/` (esquemas de packs, templates válidos, idempotencia de bootstrap/upgrade, presupuestos). | 2 |

---

## 5. Restricciones de diseño transversales

- Preferencia de mecanismo, en orden: **check automatizado > template > skill on-demand > prompt versionado > regla global.**
- Cero duplicación: una práctica se define en un solo lugar y se referencia.
- Todo prompt nuevo sigue el formato de `prompts/` (metadata YAML, versionado `v1`, resolución determinista, `check-boundary`).
- Herramientas open source y gratuitas por defecto. Toda herramienta paga o SaaS se marca como opcional.
- Cada herramienta propuesta se verifica como vigente y mantenida. Si no podés verificarlo, `UNKNOWN`.
- Lenguaje de los artefactos: seguí la convención actual del repo (verificá si las specs/ADRs existentes están en inglés o en español).
- Mantener el lenguaje ubicuo: todo término nuevo se agrega a `GLOSSARY.md` (proponelo en la spec; no edites el glosario ahora).

---

## 6. Entregables

Creá exactamente esta estructura (ajustá la numeración a la existente si ya hay specs/ADRs):

```
docs/roadmap/
  00-baseline.md          # Fase 1: inventario + verificación de cada ID (estado + evidencia)
  ROADMAP.md              # Plan completo (ver 6.1)
  roles-matrix.md         # Matriz de roles (sección B)
  traceability.md         # ID → spec → slices → estado
  open-questions.md       # Decisiones humanas pendientes (ver sección 8)
specs/<NNN-slug>/
  spec.md                 # Una por épica/capacidad (ver 6.2)
  tasks.md                # Slices <= 400 líneas, orden y dependencias
docs/adr/
  NNNN-<decision>.md      # Uno por decisión arquitectónica relevante, Status: Proposed
```

### 6.1 Contenido de `ROADMAP.md`

1. Resumen ejecutivo (máx. 15 líneas): estado actual, brechas principales, propuesta.
2. **Fase 0: Higiene** (pendientes del audit confirmados).
3. Releases propuestas con objetivo, specs incluidas, criterio de "release terminada" y riesgos. Sugerencia de partida (reordená con justificación):

| Versión | Contenido |
|---|---|
| **v2.6** (rápido, alto impacto) | A-03 contrato de comandos, C-05 etapa 1 (gitleaks + SAST + SCA), A-04 enforcement básico, C-01 NFR en spec, A-05 `doctor`, D-03. |
| **v2.7** | A-01 modos de entrada (Health Audit + reverse-spec), C-04 mutation testing sobre el diff, B-02 threat modeling, E-01 evals. |
| **v3.0** | A-02 packs, C-02/C-06/C-07 templates de dev env, CI y contenedores, A-06 upgrade, B roles nuevos, D-01/D-02/D-04. |
| **v3.x** | C-08 infra, C-09 observabilidad, C-10 performance, C-11 contratos, C-12 docs, C-13 fin de vida, E-02 telemetría/DORA, E-03. |

4. Grafo de dependencias entre specs (Mermaid).
5. Impacto total estimado sobre los presupuestos de `GLOBAL_RULES.md` por release (antes/después).
6. Riesgos del plan y mitigaciones.
7. Lo que se decidió **no** hacer y por qué.

### 6.2 Contenido mínimo de cada `spec.md`

- `Status: Draft` · Tier · IDs cubiertos · Release objetivo.
- Problema y objetivo (por qué).
- Alcance / fuera de alcance.
- Diseño propuesto: componentes afectados en `ai-workflow` (rules, skills, prompts, CLIs, templates, tests) y su comportamiento en Antigravity **y** Claude Code.
- **Criterios de aceptación** `S#` en Given/When/Then, falsificables.
- NFR aplicables.
- Impacto en el presupuesto de contexto.
- Riesgos (`Risk: <eje>`), plan de rollback, compatibilidad con proyectos ya inicializados.
- Tests a agregar en `tests/`.
- ADRs relacionados y preguntas abiertas.

---

## 7. Proceso sugerido

1. **Fase 1:** verificación y baseline (sección 3). Si hay divergencias mayores, detenerse y reportar.
2. **Fase 2:** clasificar cada ID de la sección 4 y agrupar en épicas/specs.
3. **Fase 3:** redactar ADRs para las decisiones estructurales (como mínimo: formato de packs, task runner del contrato de comandos, estrategia de enforcement dual Antigravity/Claude Code, sandbox de agentes, herramienta de IaC).
4. **Fase 4:** redactar specs y `tasks.md`.
5. **Fase 5:** armar `ROADMAP.md`, `traceability.md`, `roles-matrix.md` y `open-questions.md`.
6. **Fase 6:** **autochequeo adversarial.** Revisá tu propio plan buscando: IDs sin cubrir, reglas que inflan `GLOBAL_RULES.md`, duplicaciones, specs sin criterios falsificables, Tier mal asignado, dependencias circulares, herramientas no verificadas. Corregí y documentá el resultado al final de `ROADMAP.md`.
   Si `ai-delegate` está disponible, **proponé** (no ejecutes sin aprobación) que el Spec-Challenge cross-vendor del plan lo haga el otro agente en modo `plan`.
7. **Parada:** entregá el resumen final y esperá aprobación.

---

## 8. Decisiones humanas a relevar (mínimo; incluilas en `open-questions.md`)

Para cada una, presentá opciones con pros/contras y una recomendación.

1. Proveedor de CI prioritario: GitHub Actions, GitLab CI o ambos desde el inicio.
2. Cloud objetivo para el pack `infra`: AWS, GCP, Azure, ninguno por ahora, o local-first (Docker Compose / k3d) primero.
3. Orden de los packs de lenguaje/tipo (sugerencia: Python/FastAPI y TS/React/Node primero, después Go, React Native y Java).
4. Task runner del contrato de comandos (`just` / `make` / `mise`).
5. Nivel de enforcement deseado: ¿los hooks bloquean o solo advierten en una primera etapa?
6. Alcance de la telemetría (E-02): qué se registra y dónde (solo local).
7. Qué hacer si Antigravity no soporta hooks equivalentes: asimetría aceptada, wrapper vía CLI o restricción de rol.
8. Umbrales: mutation score mínimo, cobertura de diff mínima, severidades que bloquean el merge.

---

## 9. Definition of Done de esta tarea de planificación

- [ ] `00-baseline.md` con **todos** los IDs (P-01..P-09, A-01..A-06, B-01..B-10, C-01..C-13, D-01..D-04, E-01..E-04) clasificados con evidencia.
- [ ] Todo ID `CONFIRMED`/`PARTIAL` está cubierto por al menos una spec (verificable en `traceability.md`).
- [ ] Cada spec tiene criterios `S#` falsificables, Tier, impacto en presupuesto, riesgos y rollback.
- [ ] Ninguna release proyecta superar `200` líneas / `24 KB` en reglas globales.
- [ ] Los ADRs de decisiones estructurales están en `Proposed`.
- [ ] El autochequeo adversarial está documentado.
- [ ] No se modificó ningún archivo existente ni se ejecutó ningún comando con efectos secundarios.
- [ ] Todo quedó en `Draft`/`Proposed` y la ejecución se detuvo esperando aprobación humana.

---

## 10. Formato de tu respuesta final en el chat

Breve, sin repetir los documentos:

1. Lista de archivos creados.
2. Hallazgos de la Fase 1 que contradicen este prompt (si los hay).
3. Top 5 de prioridades del roadmap y por qué.
4. Las decisiones humanas que bloquean el avance.
5. Confirmación explícita de que no implementaste nada y estás esperando aprobación.
