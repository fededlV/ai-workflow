# Glossary (`GLOSSARY.md`)

Ubiquitous terminology for the **AI-Workflow v2.5** multi-agent software development environment:

- **Director Agent:** The primary interactive model in the user's active chat session (recommended default: `Gemini 4 Hydrogen` in Antigravity or `Claude Sonnet 5.5` in Claude Code). Performs objective triage, hydrates prompts, delegates execution/verification according to the Tier matrix, and reports results.
- **Builder Agent (Executor):** The model or subagent executing a vertical slice (`T#`) via TDD (`Red -> Green -> Refactor`), chosen for optimal quality-to-cost ratio for the active Tier.
- **Superior Verifier (`adversarial-verifier`):** A strictly read-only agent running on a higher-capability model (`Gemini 4 Argon` or `Claude Opus 5.5`) that audits diffs against `spec.md` (`S#`) and emits structured RDD findings without ever editing code.
- **Objective Tier Triage (`Tier 1 | Tier 2 | Tier 3`):**
  - **Tier 1 (Fast Track):** Changes `<= 100` lines that do not touch any path in `## High-Risk Surfaces` and do not alter public contracts. Uses Zero-Hop prompt synthesis and local verification (tests + lint + diff bounds) with no superior model call unless checks fail.
  - **Tier 2 (Standard Feature):** New behavior or UI outside `## High-Risk Surfaces`. Uses concise `spec.md` + `tasks.md`, intermediate Builder, and same-family flagship Verifier in RDD (crossing vendors only if the `risk` lens reports findings).
  - **Tier 3 (Critical / Architecture):** Any change touching `## High-Risk Surfaces`. Requires flagship design, cross-vendor **Spec-Challenge prior to human approval**, strict TDD, and mandatory cross-vendor flagship adversarial review in RDD.
- **High-Risk Surfaces:** Closed list of repository paths and domains declared in `AGENTS.md` (`## High-Risk Surfaces`) that automatically trigger Tier 3.
- **Prompt Library (`~/.config/ai-workflow/prompts/<role>/<task>.md`):** Versioned Markdown files storing all historical prompt versions (`v1..vN`), YAML metadata (`id`, `model_targets`, `current`, `pinned`, `max_lines`, `versions`), and metrics deltas.
- **Prompt Retro:** Post-slice step in `sdlc-release-and-observability` that inspects RDD receipts and verification metrics; auto-applies `v(n+1)` (`status: pending_review`) only when the same finding category recurs **at least twice (`>= 2`)** on the same version while respecting `max_lines` (`60`). Automatically reverts (`status: reverted`) if metrics worsen on two consecutive tasks.
- **Symmetric Bridge (`~/.local/bin/ai-delegate` -> `~/.config/ai-workflow/bin/ai-delegate`):** CLI wrapper enabling bidirectional delegation (`ai-delegate claude` via `claude` CLI and `ai-delegate gemini` via `agy` CLI) with prompt resolution, `--worktree` isolation, and persistent `session_id` tracking in `specs/<slug>/handoff.md` (`--resume` for Claude, `--conversation` for Gemini/Antigravity).
- **Entry Mode (Greenfield / In-Progress / Legacy):** Repository onboarding classification detected by `bin/lib/detect_mode.py` to select appropriate non-destructive templates and read-only analysis prompts.
- **Reverse-Spec:** Read-only reconstruction of `AGENTS.md`, `GLOSSARY.md`, retroactive ADRs, and Doc-vs-Code Discrepancies for an in-progress repository (`architect/reverse-spec`).
- **Onboarding Health Audit:** Single-pass 8-axis read-only audit of a legacy/production repository producing an Impact × Effort × Risk backlog, characterization plan, and migration roadmap (`reviewer/health-audit`).
- **Strangler Fig Plan:** Incremental migration strategy that wraps legacy modules behind tested seams and replaces them slice-by-slice without big-bang rewrites.
- **Diff Mutation Score:** Percentage of mutants killed exclusively on lines modified in the current diff (`>= 70%` advisory in `v2.7`, blocking in `v3.0`).
- **STRIDE Threat Model:** Structured six-category security analysis (`Spoofing`, `Tampering`, `Repudiation`, `Information Disclosure`, `Denial of Service`, `Elevation of Privilege`) required for Tier 3 specifications.
- **Architecture Fitness Function:** Automated, repeatable test (`import-linter`, `dependency-cruiser`, `ArchUnit`) enforcing structural boundaries in CI.
- **Prompt Golden Set:** Versioned JSONL fixture suite (`evals/prompts/<role>/<task>.jsonl`) with deterministic `expected_findings` and `must_not_miss` assertions used to catch prompt regressions offline.
- **Workflow Pack:** Modular, collision-free bundle under `packs/<name>/` (`pack.json`, exported files, and pack-scoped skills) activated per project without adding global context bytes.
- **Project Manifest (`.ai-workflow.yml`):** Per-repository YAML contract recording `workflow_version`, `entry_mode`, ordered `packs[]`, `task_runner`, and `ci_provider`.
- **Non-Destructive Upgrade:** SemVer-tracked `ai-workflow upgrade` workflow that adds new files, preserves user-customized files as `[MANUAL-MERGE]` via SHA-256 comparison, and refuses downgrades or symlink escapes.
- **Agent Execution Sandbox:** Non-root, digest-pinned `.devcontainer` environment with strict workspace-only mounts and zero host credential or Docker socket exposure.
- **Immutable Artifact Promotion:** CI/CD pattern (*build once, deploy many*) where a single signed container digest is promoted from preview through E2E to a manually gated production environment.
- **OCI Hardened Image:** Multi-stage, digest-pinned container image running as non-root with exec-form `HEALTHCHECK`, OCI metadata labels, and zero build-layer secrets.
- **MCP Allowlist (`policies/mcp-allowlist.json`):** Per-agent approved MCP server inventory and launcher pinning policy verified read-only by `ai-workflow doctor --global`.
- **Prompt-Injection Isolation (`<untrusted_data>`):** Mechanical wrapping of external untrusted text via `ai-delegate --untrusted-file` with closing-delimiter injection rejection and explicit skill-level data-vs-instruction rules.
- **Role-Permission Matrix (`policies/role-permissions.json`):** Schema-validated 11-role permission contract enforced fail-closed by `bin/ai-delegate` with an immutable `plan` floor for `reviewer` and `architect`.
- **Plan-Only IaC Boundary:** Mechanical `PreToolUse` and CI guardrail permitting agents to run `fmt`/`validate`/`plan` while strictly blocking `apply`, `destroy`, state mutations, and wrapped IaC executions.
- **Policy-as-Code Gate:** Automated static verification of IaC plans and manifests (`Checkov`, `OPA/Conftest`) blocking public storage, wildcard IAM (`*:*`), and unencrypted volumes before merge.
- **FinOps Cost Diff:** Pull-request infrastructure spend delta estimation (`Infracost`) paired with budget alerts to prevent unexpected cloud cost regressions.
- **SLI/SLO Error Budget:** Quantitative reliability target (`SLO`) over a service-level indicator (`SLI`) whose remaining budget governs release velocity and symptom-based alerting.
- **Blameless Postmortem:** Structured post-incident review (`docs/sre/postmortem-blameless.md`) focusing on systemic detection gaps and preventive action items rather than individual fault.
- **Performance Budget:** Falsifiable latency (`k6` p95) and frontend Core Web Vitals (`LCP`, `CLS`, `TBT`/`INP`) thresholds enforced in CI before scaling or release.
