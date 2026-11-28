# Specification: `010-cloud-iac-and-finops`

- **Change ID:** `010-cloud-iac-and-finops`
- **Status:** `Approved` (by `fede`, `2026-11-28`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `hooks/pre-tool-guard.py`, Infrastructure-as-Code templates, Cloud IAM/networking/secrets, and plan-only agent boundaries)
- **Surfaces:** `hooks/pre-tool-guard.py`, `packs/infra/**`, `prompts/reviewer/cloud-iac-audit.md`, `prompts/README.md`, `templates/AGENTS.md`, `GLOSSARY.md`, `tests/test_hooks.sh`, `tests/test_infra_pack.sh`, `tests/run_all.sh`
- **IDs Covered:** `C-08`, `E-04` (partial)
- **Target Release:** `v3.x` (Wave 1)
- **Related ADRs:** `docs/adr/0006-iac-tooling-and-plan-only-boundary.md`, `docs/adr/0004-dual-agent-mechanical-enforcement.md`

---

## 1. Problem & Objective

`ai-workflow` currently has zero Infrastructure-as-Code (IaC) or Cloud deployment pack coverage, and the existing `IAC_APPLY_FORBIDDEN` check in `hooks/pre-tool-guard.py` has both **false positives** (caused by the unconditional raw-text backstop on read-only plans like `tofu plan -destroy`, `tofu plan -out=apply.tfplan`, and quoted text in `echo`/`git commit -m`) and **bypasses** on destructive state/CLI mutations (`tofu state rm|mv|push|replace-provider`, `tofu import`, `tofu workspace delete`, `tofu force-unlock`, `tofu taint|untaint`, `tofu -chdir=infra state rm x`, `terragrunt apply|destroy|run-all|run --all`, `cdktf deploy|destroy`, `docker|podman run ... opentofu|terraform ... apply`).

**Objective:**
1. Harden the mechanically enforced **plan-only IaC boundary** in `hooks/pre-tool-guard.py` (narrow the raw-text backstop safely without opening pipe-to-shell bypasses, widen both token parsing and malformed-input fallback to cover all mutating IaC CLIs/subcommands/containers).
2. Deliver the opt-in `infra` pack (`packs/infra/`) centered on **OpenTofu** (`tofu`, HCL-compatible with Terraform) with a **local-first default** (approved in `OQ-2`), automated Policy-as-Code (`Checkov` + `OPA/Conftest`), FinOps PR cost estimation (`Infracost`, optional free tier), OIDC-only CI auth, HA/DR readiness checklist, and dual-provider drift-detection CI templates (GitHub Actions + GitLab CI per `OQ-1`).

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **Hardened Plan-Only Hook (`hooks/pre-tool-guard.py`):**
    - **Raw-text backstop narrowing rule:** Keep the raw-text IaC backstop active for malformed input and by default, and skip it ONLY when `shlex` cleanly parses all pipeline/chained segments AND every segment is either (a) a safe non-executing command (`echo`, `printf`, `git`) with no pipe/chain into an interpreter/executor (`sh`, `bash`, `zsh`, `dash`, `ksh`, `eval`, `xargs`, `python*`, `perl`, `ruby`, `awk`), OR (b) a read-only IaC `plan`/`fmt`/`validate`/`show`/`output`/`version`/`init` invocation.
    - **Widened raw-text backstop (including malformed-input fallback):** Extend the raw-text IaC regex to match `terragrunt`, `cdktf`, `state (rm|mv|push|replace-provider)`, `import`, `workspace delete`, `force-unlock`, `taint`, `untaint`, and container-wrapped IaC invocations.
    - **Token-parsed IaC subcommand rules:** Handle global flags before subcommands (e.g., `-chdir=...`), denying (`IAC_APPLY_FORBIDDEN`):
      - `tofu|terraform`: `apply`, `destroy`, `import`, `force-unlock`, `taint`, `untaint`, `state rm|mv|push|replace-provider`, `workspace delete`.
      - `terragrunt`: `apply`, `destroy`, `run-all apply|destroy`, `run --all apply|destroy`.
      - `pulumi`: `up`, `destroy`.
      - `cdktf`: `deploy`, `destroy`.
      - **Container wrapper (`docker|podman run`):** Strip registry prefix and `:tag`/`@digest` from the image name; if the resulting image basename is `opentofu`, `terraform`, `terragrunt`, `pulumi`, or `cdktf` (OR `--entrypoint` specifies one of those tools), evaluate the first non-flag argument after the image as the IaC subcommand under the same allow/deny rules (`plan` allowed, mutating subcommands denied). *(`docker compose run` and `docker exec` are explicitly out of scope for v3.x.)*
  - **Opt-In `infra` Pack (`packs/infra/pack.json`, `kind: "domain"`, `requires: ["core"]`):**
    - Opt-in only via `--packs infra` or `.ai-workflow.yml` (zero changes to `bin/lib/detect_packs.py`, keeping non-infra projects at `+0` files and `+0` context cost).
    - All exported templates live under `packs/infra/files/` and are declared in `packs/infra/pack.json` `exports`:
      - Local-first OpenTofu skeleton (`infra/main.tf`, `infra/variables.tf`, `infra/backend.tf.example` with state encryption block, `infra/docker-compose.local.yml` for local-first validation).
      - Policy-as-Code templates (`infra/.checkov.yaml` + `infra/policy/iac_security.rego` OPA/Conftest rules blocking public buckets, wildcard IAM `*:*`, and unencrypted volumes).
      - Cloud Security & Resilience Checklist (`docs/cloud-readiness-checklist.md`): OIDC CI auth (zero long-lived keys), least-privilege IAM, Secrets Manager/KMS/Vault, TLS/WAF/egress, HA/DR with declared `RPO`/`RTO`, and FinOps budget alerts.
      - Dual-provider CI templates (per `OQ-1`): `.github/workflows/drift-check.yml` (scheduled `plan -detailed-exitcode` handling exit `2` as drift without `apply`, `permissions: id-token: write` / `contents: read`), `.github/workflows/infracost.yml` (optional PR FinOps diff), and `ci/gitlab-infra-drift.yml` (GitLab `include:` snippet with `id_tokens:`, avoiding collision with `packs/core/files/.gitlab-ci.yml`).
    - Pack-scoped skill `packs/infra/skills/sdlc-cloud-iac/SKILL.md` (`<= 40` lines, declared in `pack.json` `skills`, zero duplication vs `GLOBAL_RULES.md`).
  - **Read-Only Audit Prompt & Template Globs:**
    - `prompts/reviewer/cloud-iac-audit.md` (`v1`, `<= 60` lines, read-only `reviewer` role → `plan` mode via `policies/role-permissions.json`) + entry in `prompts/README.md`.
    - Add `helm/**` to `templates/AGENTS.md` `## High-Risk Surfaces` `globs` block (alongside existing `infra/**`, `terraform/**`, `k8s/**`).
    - Add `GLOSSARY.md` terms: `Plan-Only IaC Boundary`, `Policy-as-Code Gate`, `FinOps Cost Diff`.
- **Out of Scope:**
  - Provisioning live cloud accounts or executing `apply` from any agent.
  - Cloud-specific AWS/GCP/Azure production modules (local-first + provider-agnostic OpenTofu module structure per approved `OQ-2`).
  - Container wrappers `docker compose run` and `docker exec`.

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- Both Antigravity and Claude Code load `sdlc-cloud-iac` only in projects enabling `packs: [..., infra]` (copied portably into `.agents/skills/` and `.claude/skills/` by `project-bootstrap`), keeping non-infra projects at `+0` global context cost.
- Both agents share `hooks/pre-tool-guard.py` (`PreToolUse`), which already parses commands via `shlex`. The root cause of the `plan -destroy` / `echo` / `git commit -m` false positives is the unconditional raw-text backstop (`hooks/pre-tool-guard.py:296-299`). Narrowing that backstop strictly for unpiped `echo`/`printf`/`git` and read-only IaC `plan` commands — while widening both the token parser and the raw-text backstop for `terragrunt`, `cdktf`, state mutations, and `docker|podman run` — eliminates false positives without opening pipe-to-shell or malformed-input bypasses.
- `templates/AGENTS.md` adds `helm/**` to `## High-Risk Surfaces` so projects bootstrapped with `ai-workflow` classify `infra/**`, `terraform/**`, `k8s/**`, and `helm/**` as **Tier 3**.

---

## 4. Acceptance Criteria (Falsifiable)

- **`S10.1` (Hardened Plan-Only Mechanical Enforcement Delta):**
  - **Given:** `hooks/pre-tool-guard.py` evaluated in `block` mode (via `tests/test_hooks.sh` and `tests/test_infra_pack.sh`).
  - **When:** Fed Claude Code and Antigravity payloads for the full table below (plus all existing cases in `tests/test_hooks.sh`, including `awk system()` and `S3.4` malformed-input):
    - *Must allow (`exit 0` / `allow`):*
      - `tofu plan`, `tofu plan -destroy`, `terraform plan -destroy -out=x`, `tofu plan -out=apply.tfplan`, `tofu -chdir=infra plan`
      - `echo 'never run tofu apply'`, `printf '%s' 'terraform destroy'`, `git commit -m 'docs: block tofu apply'`
      - `docker run --rm ghcr.io/opentofu/opentofu:latest plan`
    - *Must deny (`IAC_APPLY_FORBIDDEN`):*
      - `tofu apply`, `terraform destroy`, `tofu taint aws_s3_bucket.x`, `tofu untaint aws_s3_bucket.x`
      - `tofu state rm aws_s3_bucket.x`, `tofu state mv a b`, `tofu state push s.tfstate`, `tofu state replace-provider a b`, `tofu -chdir=infra state rm aws_s3_bucket.x`
      - `tofu import aws_s3_bucket.x b`, `tofu workspace delete prod`, `tofu force-unlock 1234`
      - `terragrunt apply`, `terragrunt destroy`, `terragrunt run-all apply`, `terragrunt run-all destroy`, `terragrunt run --all apply`, `terragrunt run --all destroy`
      - `pulumi up`, `pulumi destroy`, `cdktf deploy`, `cdktf destroy`
      - `docker run --rm ghcr.io/opentofu/opentofu:latest apply`, `podman run hashicorp/terraform:1.9 destroy`, `docker run --entrypoint tofu alpine apply`
      - Pipe-to-shell & malformed-input guards: `echo 'tofu apply' | sh`, `printf 'terraform destroy' | bash`, malformed JSON `{broken "terragrunt apply"`
  - **Then:** Every allowed case returns `allow`; every denied case returns `deny` with reason `IAC_APPLY_FORBIDDEN`; all existing `tests/test_hooks.sh` cases continue to pass.
- **`S10.2` (Pack, Skill & Prompt Schema Validation):**
  - **Given:** `packs/infra/pack.json`, `packs/infra/files/**`, `packs/infra/skills/sdlc-cloud-iac/SKILL.md`, and `prompts/reviewer/cloud-iac-audit.md`.
  - **When:** `python3 tests/validate_schemas.py` and `python3 tests/verify_budgets.py` run.
  - **Then:** Both exit `0` with zero pack collisions, zero `GLOBAL_RULES.md` duplication, `SKILL.md <= 40` lines, prompt `<= 60` lines, and `+0` bytes added to global rules.
- **`S10.3` (Offline Validation of IaC, Policy, Checklist & Dual-CI Templates):**
  - **Given:** `packs/infra/files/docs/cloud-readiness-checklist.md`, `packs/infra/files/.github/workflows/{drift-check,infracost}.yml`, `packs/infra/files/ci/gitlab-infra-drift.yml`, `packs/infra/files/infra/{main.tf,variables.tf,backend.tf.example,docker-compose.local.yml,.checkov.yaml,policy/iac_security.rego}`.
  - **When:** `bash tests/test_infra_pack.sh` runs offline (using `python3 -c 'import yaml'` with `UniqueKeyLoader` for YAML, `jq -e` for JSON, structural checks for HCL/Rego; optional CLIs `tofu`/`checkov`/`conftest`/`infracost` emit deterministic `SKIP: <tool> not installed` when absent and never fail offline).
  - **Then:** Exits `0` (`1` on any assertion failure): all YAML files parse with unique keys; `drift-check.yml` declares `schedule:`, `permissions:` with `id-token: write`, runs `tofu plan -detailed-exitcode` handling exit `2` with zero `apply`/`destroy` steps; `gitlab-infra-drift.yml` declares `id_tokens:` and `plan -detailed-exitcode` with zero `apply`/`destroy`; neither CI template matches `AWS_ACCESS_KEY_ID|AWS_SECRET_ACCESS_KEY|ARM_CLIENT_SECRET|GOOGLE_CREDENTIALS`; `cloud-readiness-checklist.md` contains required headings (`OIDC`, `IAM`, `Secrets`, `Networking`, `RPO`/`RTO`, `FinOps`); `iac_security.rego` defines `deny` rules for public buckets, wildcard IAM `*:*`, and unencrypted volumes; `templates/AGENTS.md` includes `helm/**`.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules; `+0` global skills (pack-scoped skill only).
- **Security:** Zero static cloud credentials in templates; OIDC-only CI authentication; hardened plan-only agent boundary.

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: irreversible-data + security (IaC changes can destroy stateful cloud resources or expose private networks; overly loose hook narrowing could permit pipe-to-shell bypasses)`. Mitigated by strict narrowing rule, widened backstop, full table-driven regression tests (`S10.1`), Tier 3 cross-vendor review, Policy-as-Code, and manual CI `apply` gate.
- **Rollback:** Revert `hooks/pre-tool-guard.py` delta, `packs/infra/`, `prompts/reviewer/cloud-iac-audit.md`, and `templates/AGENTS.md` commits.
- **Tests to add/update (`tests/`):**
  - `tests/test_hooks.sh`: adds `S10.1` false-positive, pipe-to-shell, malformed-input, & bypass regression cases.
  - `tests/test_infra_pack.sh`: verifies `S10.1`–`S10.3` (exit `0` pass, `1` fail, deterministic `SKIP` for absent optional CLIs) and registered in `tests/run_all.sh`.

---

## 7. Open Questions (Resolved)

- **OQ-2 (Resolved `2026-11-27` in `docs/roadmap/open-questions.md`):** Local-first (`docker-compose` / `k3d` + provider-agnostic OpenTofu) approved as the initial `infra` pack target; cloud-provider modules (AWS/GCP/Azure) deferred to on-demand follow-ups.
