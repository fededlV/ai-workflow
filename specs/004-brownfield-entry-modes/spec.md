# Specification: `004-brownfield-entry-modes`

- **Change ID:** `004-brownfield-entry-modes`
- **Status:** `Draft`
- **Tier:** `Tier 2` (Bootstrap detection, new on-demand brownfield prompts/skills, non-destructive scaffolding; zero High-Risk Surfaces mutated unless permissions change)
- **IDs Covered:** `A-01`, `E-04` (partial)
- **Target Release:** `v2.7`
- **Related ADRs:** `docs/adr/0002-pack-and-profile-architecture.md`

---

## 1. Problem & Objective

`bin/project-bootstrap` currently copies static templates blindly without distinguishing whether a repository is:
1. **Greenfield** (empty / brand-new repo needing Discovery → Product Brief → NFRs → Stack ADR → CI from commit 1).
2. **In-Progress** (active repo with code but missing `AGENTS.md`/`GLOSSARY.md`/ADRs/specs, needing **reverse-spec** reconstruction and doc-vs-code discrepancy reporting).
3. **Legacy / Production** (deployed software needing a single-pass **Onboarding & Health Audit** covering architecture, tech debt, security, dependencies, infra, observability, tests, and docs, outputting an Impact × Effort × Risk prioritized backlog + characterization-test plan + *strangler fig* strategy).

**Objective:** Add automatic entry-mode detection (with `--dry-run` and human confirmation) to `project-bootstrap` / `ai-workflow init`, plus dedicated read-only audit & reverse-spec prompts and templates.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - Heuristic mode detector (`bin/lib/detect_mode.py`): inspects commit count, source files, CI configs, git tags/releases, Dockerfile/deploy manifests to propose `greenfield | in-progress | legacy`, always overridable via `--mode <mode>` and previewable via `--dry-run`.
  - **Greenfield flow:** scaffolds Product Brief (`docs/product-brief.md`), NFR baseline, ADR-0001 stack template, and CI skeleton.
  - **In-Progress flow (*reverse-spec*):** new read-only prompt `prompts/architect/reverse-spec.md` (`v1`, `<= 60` lines) that reconstructs `AGENTS.md`, `GLOSSARY.md`, retroactive ADRs, and current-state specs while explicitly listing **Doc-vs-Code Discrepancies**.
  - **Legacy flow (*Onboarding & Health Audit*):** new read-only prompt `prompts/reviewer/health-audit.md` (`v1`, `<= 60` lines) + template `templates/docs/health-audit-report.md` producing a prioritized backlog (Impact × Effort × Risk), characterization-test plan, and strangler-fig migration roadmap.
  - Extend `sdlc-intake-and-spec` (concise pointer, zero duplication) to route by entry mode.
- **Out of Scope:**
  - Automatically editing or refactoring legacy production code during onboarding (audit and reverse-spec are strictly read-only analysis; fixes happen later via approved specs).

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

| Mode | Detection Signals | Generated Artifacts (Non-Destructive) | Read-Only Prompt |
| :--- | :--- | :--- | :--- |
| `greenfield` | `<= 3` commits and no `src/`/`app/`/`cmd/` | `AGENTS.md`, `docs/product-brief.md`, `docs/adr/0001-stack.md`, Command Contract | `product/brief` (`009`) |
| `in-progress` | Source code present, no release tags/deploy manifests | `AGENTS.md` (draft), `GLOSSARY.md` (draft), `docs/reverse-spec-report.md` | `architect/reverse-spec` |
| `legacy` | Release tags (`v*`) OR deploy manifests (`Dockerfile`, `k8s/`, `netlify.toml`, `terraform/`, CI deploy jobs) | `AGENTS.md` (draft), `docs/health-audit-report.md`, `specs/000-characterization-baseline/` | `reviewer/health-audit` |

Both Antigravity and Claude Code run the same CLI (`ai-workflow init --dry-run` / `project-bootstrap --dry-run`) and invoke the same versioned prompts via `ai-workflow prompts resolve` or `ai-delegate --prompt-id ...` (automatically enforced as `plan` mode for `architect/*` and `reviewer/*`).

**Proposed `GLOSSARY.md` additions:** `Entry Mode (Greenfield / In-Progress / Legacy)`, `Reverse-Spec`, `Onboarding Health Audit`, `Strangler Fig Plan`.

---

## 4. Acceptance Criteria (Falsifiable)

- **`S4.1` (Accurate Mode Detection):**
  - **Given:** Three temp repos: (a) empty git repo, (b) repo with `src/app.py` and 10 commits, no tags/deploy, (c) repo with `src/app.py`, `Dockerfile`, and git tag `v1.2.0`.
  - **When:** `python3 bin/lib/detect_mode.py <dir> --json` runs on each.
  - **Then:** Returns `greenfield`, `in-progress`, and `legacy` respectively with explicit `signals[]` evidence and exit `0`.
- **`S4.2` (Non-Destructive `--dry-run`):**
  - **Given:** An existing legacy repo with `README.md` and `Dockerfile` and no `AGENTS.md`.
  - **When:** `project-bootstrap <dir> --dry-run` runs.
  - **Then:** Exits `0`, prints detected mode `legacy`, lists planned `[CREATE]` files, and creates/modifies **zero** files on disk.
- **`S4.3` (Prompt Schema Compliance):**
  - **Given:** `prompts/architect/reverse-spec.md` and `prompts/reviewer/health-audit.md`.
  - **When:** `python3 tests/validate_schemas.py` runs.
  - **Then:** Exits `0`; both prompts are `<= 60` lines, valid YAML frontmatter, and enforced read-only (`plan` mode) by `ai-delegate`.
- **`S4.4` (Backlog & Discrepancy Output Structure):**
  - **Given:** `templates/docs/health-audit-report.md`.
  - **When:** Validated by `tests/test_t3_templates.sh`.
  - **Then:** Contains sections for all 8 audit axes (Architecture, Tech Debt, Security, Dependencies, Infra, Observability, Tests, Docs), Impact × Effort × Risk table, Characterization Test Plan, and Strangler Fig Plan.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules.
- **Safety:** Strictly non-destructive (`--dry-run` supported, never overwrites existing files without explicit `--force`).
- **Performance:** Mode detection completes in `< 300ms`.

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: shared-contracts (misclassifying a repo mode could scaffold unnecessary files)`. Mitigated by mandatory `--dry-run` preview, `--mode` override, and human confirmation prompt.
- **Rollback:** Revert commits; `project-bootstrap` remains backward-compatible with default invocation.
- **Tests to add (`tests/`):**
  - `tests/test_entry_modes.sh`: validates `S4.1`–`S4.4` across synthetic greenfield, in-progress, and legacy repos.

---

## 7. Open Questions

- None blocking (mode detection heuristics can be tuned with real user repos during pilot).
