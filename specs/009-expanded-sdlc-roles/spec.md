# Specification: `009-expanded-sdlc-roles`

- **Change ID:** `009-expanded-sdlc-roles`
- **Status:** `Draft`
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: agent permission matrix by role, MCP allowlist governance, and prompt-injection isolation rules)
- **IDs Covered:** `B-01`, `B-03`, `D-01`, `D-02`, `D-04`, `E-04` (partial)
- **Target Release:** `v3.0`
- **Related ADRs:** `docs/adr/0004-dual-agent-mechanical-enforcement.md`, `docs/adr/0005-agent-execution-sandbox-devcontainer.md`

---

## 1. Problem & Objective

1. **Missing Product & UX/A11y roles (`B-01`, `B-03`):** Specs currently start without a validated Product Brief ("why", target users, JTBD, success metrics, RICE/MoSCoW priority), and frontend QA lacks formal WCAG 2.2 AA standards, `axe-core` integration, and a Figma-to-component workflow.
2. **Formal AI Agent Security Gaps (`D-01`, `D-02`, `D-04`):** MCP servers are not governed like dependencies (no allowlist/pinning/inventory), skills reading untrusted external content (web pages, issues, dependency READMEs, tool outputs) lack explicit data-vs-instruction isolation rules, and per-role least-privilege permissions are not formally codified.

**Objective:** Add the Product/PO (`product/brief`) and UX/Accessibility (`qa/ux-a11y-audit` + WCAG 2.2 AA / `axe-core` / Figma bridge) roles, plus formal MCP allowlist governance, prompt-injection isolation rules, and a machine-verifiable Role-Permission Matrix enforced by `ai-delegate` and `doctor`.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **Product / PO (`B-01`):** Read-only prompt `prompts/product/brief.md` (`v1`, `<= 60` lines) + `templates/docs/product-brief.md` (Problem, Users, JTBD, Success Metrics, Non-Goals, Risks, RICE/MoSCoW). Update `templates/specs/_template/spec.md` with a `Product Brief:` reference field.
  - **UX / Accessibility (`B-03`):** Read-only prompt `prompts/qa/ux-a11y-audit.md` (`v1`, `<= 60` lines) + WCAG 2.2 AA checklist & `axe-core` check in `sdlc-qa-and-browser` + optional Figma MCP design-to-component workflow note (only when Figma MCP is installed/allowlisted).
  - **MCP Supply-Chain Governance (`D-01`):** Repo-tracked `policies/mcp-allowlist.json` declaring approved MCP servers per agent (`claude`, `antigravity`), pinned versions/packages, and minimal exposed tool scope; verified by `ai-workflow doctor --global`.
  - **Prompt-Injection Isolation (`D-02`):** Explicit data-vs-instruction isolation protocol in `sdlc-qa-and-browser`, `sdlc-security-and-adversarial-review`, and `bin/ai-delegate` (wrapping untrusted external inputs in explicit data delimiters; forbidding tool execution triggered by untrusted page/issue content).
  - **Formal Role-Permission Matrix (`D-04`):** Machine-readable `policies/role-permissions.json` mapping every role (`product`, `architect`, `ux`, `builder`, `reviewer`, `qa`, `devops`, `sre`, `dba`, `tech-writer`, `release-manager`) to `{mode: plan|edit, fs_write: bool, shell_mutate: bool, network: none|allowlist|full, sandbox_recommended: bool}`, enforced by `bin/ai-delegate`.
- **Out of Scope:**
  - Installing the Figma MCP plugin automatically (marketplace plugins are strictly human-installed).

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- `bin/ai-delegate` reads `policies/role-permissions.json` to map any `--prompt-id <role>/<task>` deterministically to read-only (`--permission-mode plan` / `--mode plan`) vs edit-capable modes, replacing hardcoded prefix checks (`reviewer/*`, `architect/*`) so `product/*`, `sre/*`, `dba/*` analysis roles automatically default to `plan`.
- `ai-workflow doctor --global` compares live MCP configs (`~/.gemini/config/mcp_config.json`, `~/.claude.json`) against `policies/mcp-allowlist.json` and flags unapproved or unpinned MCP servers (`WARN`/`FAIL`).

**Proposed `GLOSSARY.md` additions:** `MCP Allowlist`, `Prompt-Injection Isolation`, `Role-Permission Matrix`.

---

## 4. Acceptance Criteria (Falsifiable)

- **`S9.1` (Product & UX/A11y Artifacts):**
  - **Given:** `prompts/product/brief.md`, `prompts/qa/ux-a11y-audit.md`, and `templates/docs/product-brief.md`.
  - **When:** `python3 tests/validate_schemas.py` runs.
  - **Then:** Exits `0`; both prompts are `<= 60` lines and valid YAML; `product-brief.md` includes JTBD, Success Metrics, Non-Goals, and RICE/MoSCoW.
- **`S9.2` (Policy-Driven Read-Only Enforcement in `ai-delegate`):**
  - **Given:** `policies/role-permissions.json` marking `product`, `architect`, `reviewer`, `ux` as `plan`.
  - **When:** `ai-delegate claude --prompt-id product/brief --dry-run "draft brief"` and `ai-delegate gemini --prompt-id qa/ux-a11y-audit --dry-run "audit"` run.
  - **Then:** Both compiled commands enforce `--permission-mode plan` / `--mode plan` automatically.
- **`S9.3` (MCP Allowlist Check in `doctor`):**
  - **Given:** A fixture `~/.gemini/config/mcp_config.json` containing an unlisted MCP server `"evil-mcp"`.
  - **When:** `ai-workflow doctor --global --json` runs against `policies/mcp-allowlist.json`.
  - **Then:** Reports `D-01` (`WARN`/`FAIL`) naming `evil-mcp` as unlisted.
- **`S9.4` (Prompt-Injection Delimiter Verification):**
  - **Given:** `sdlc-qa-and-browser/SKILL.md` and `bin/ai-delegate`.
  - **When:** `tests/test_agent_security.sh` runs.
  - **Then:** Verifies explicit untrusted-data isolation rules in skills and data-boundary handling in `ai-delegate`.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules; prompts and policies are resolved on demand.
- **Security:** Default-deny for unknown prompt role prefixes in `ai-delegate` (unknown roles default to `plan` read-only mode).

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: security (incorrect role-permission mapping could accidentally grant edit mode to an auditor role)`. Mitigated by default-to-`plan` fallback and exhaustive matrix tests in `tests/test_agent_security.sh`.
- **Rollback:** Revert policy files and `ai-delegate` lookup commit; previous hardcoded `plan` rules remain as fallback.
- **Tests to add (`tests/`):**
  - `tests/test_agent_security.sh`: validates `S9.1`–`S9.4` (role matrix, MCP allowlist, prompt-injection checks).

---

## 7. Open Questions

- None blocking (MCP allowlist starts seeded from the user's currently verified servers: `codebase-memory`, `codegraph`, `context7`, `engram`).
