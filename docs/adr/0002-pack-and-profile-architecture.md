# ADR 0002: Modular Pack & Profile Architecture (`.ai-workflow.yml`)

- **Date:** `2026-11-27`
- **Status:** `Accepted` (by `fede`, `2026-11-27`)
- **Related IDs:** `A-02`, `A-06`, `E-03`
- **Related Specs:** `specs/007-packs-and-profiles/spec.md`

---

## Context

`ai-workflow` v2.5 ships a single flat `templates/` directory and loads all 6 `sdlc-studio` skills globally. As we expand coverage to DevOps, containers, DevSecOps, Cloud/IaC, observability, mobile, and data pipelines, putting stack-specific rules into `GLOBAL_RULES.md` or loading every domain skill unconditionally would:
1. Violate the `<= 10,000`-byte total global rules budget (`verify_budgets.py`).
2. Inflate agent skill catalogs (Antigravity already discovers 105 skills).
3. Introduce irrelevant guidance (e.g., React Native or Terraform rules inside a pure Python CLI).

## Decision

Adopt a **declarative, composable pack architecture** rooted in `~/.config/ai-workflow/packs/` and declared per project in `.ai-workflow.yml`:

1. **Two-axis pack taxonomy:**
   - **Core (always enabled):** `core` (triage, specs, TDD, adversarial review, command contract, secret hygiene).
   - **Domain packs (optional, composable):** `web`, `api`, `mobile`, `infra`, `data`, `ai-app`.
   - **Language packs (optional, composable):** `lang-python`, `lang-ts`, `lang-go`, `lang-java`.
2. **Pack manifest (`packs/<name>/pack.json`):** Declares `name`, `version`, `kind` (`core|domain|lang`), `requires`, `skills` (on-demand paths), `templates` (relative files), `commands` (verb implementations), `ci_jobs`, `doctor_checks`, and `context_footprint_estimate`.
3. **Project manifest (`.ai-workflow.yml`):** Records `workflow_version`, `entry_mode` (`greenfield|in-progress|legacy`), `profile` (`minimal|standard|full`), `packs: [...]`, `task_runner`, and `ci_provider`.
4. **Zero-duplication rule:** Shared templates/checks live in `packs/_shared/` and are referenced by ID rather than copied. `tests/validate_schemas.py` enforces uniqueness and `>= 50`-char non-duplication across packs and `GLOBAL_RULES.md`.
5. **Auto-detection with human confirmation:** `project-bootstrap` inspects project markers (`pyproject.toml`, `package.json`, `go.mod`, `pom.xml`/`build.gradle`, `Dockerfile`, `terraform/`) and proposes packs in `--dry-run` before writing.

## Alternatives Considered

- **Single monolithic template with conditionals:** Harder to test, compose, and upgrade; mixes unrelated stacks.
- **Separate Git repos per pack:** Breaks the single-source-of-truth invariant established in ADR 0001 and complicates atomic `tests/run_all.sh` validation.

## Consequences

- **Positive:** `+0` lines added to `GLOBAL_RULES.md`; projects only load skills, templates, and CI jobs relevant to their stack; enables deterministic `ai-workflow upgrade --dry-run`.
- **Negative / Tradeoffs:** Requires schema validation (`pack.json`, `.ai-workflow.yml`) and careful ownership boundaries between `domain` and `lang` packs.
