# Versioned Prompt Library (`prompts/`)

This directory is the single versioned, self-optimizing prompt library for **AI-Workflow v2.5**.

## Schema Contract

Every prompt file (`prompts/<role>/<task>.md`) uses YAML frontmatter with the closed key set:

- `id`: `<role>/<task>` matching the relative file path without `.md`
- `model_targets`: non-empty list of intended model identifiers
- `current`: active default version (e.g. `v1`)
- `pinned`: explicit version override or `null` (resolution order: `pinned ?? current`)
- `max_lines`: `60` (hard cap on non-delimiter lines per `## vN` section)
- `versions`: list of version entries, each with required keys (`version`, `created`, `source` in `{initial, retro, manual}`, `status` in `{accepted, pending_review, reverted}`) and optional keys (`task`, `rdd_receipt`, `finding_category`, `metric_delta`)

Each version body is delimited by an exact heading `^## (v[0-9]+)$`.

## Deterministic Prompt Retro & 2-Strike Rollback

Prompt Retro compares versions using objective metrics derived from git and test outputs:

- `rdd_findings_count`: count of confirmed RDD / adversarial verifier findings
- `test_failures_before_green`: number of failing test runs before reaching green
- `fixup_diff_lines`: lines changed in fixup commits (`git diff --shortstat`)

### Tie-Breaker Rule

When both `rdd_findings_count == 0` and `test_failures_before_green == 0`, a `fixup_diff_lines` delta of `<= 15` lines is treated as a **tie** (not a regression).

### 2-Strike Rollback Rule

When a newly promoted or `pending_review` version `v(n)` is used across two consecutive tasks (`T_a`, `T_b` recorded in `## Prompt Versions`) and **both** tasks exhibit worse objective metrics than `v(n-1)`'s baseline (`rdd_findings_count > baseline`, or `test_failures_before_green > baseline`, or `fixup_diff_lines - baseline > 15`), Prompt Retro marks `v(n)` as `status: reverted`, restores `current: v(n-1)`, and clears the temporary safety pin (`pinned: null`).

## CLI Commands

- `ai-workflow prompts resolve <role/task> [--meta]`
- `ai-workflow prompts review [<role/task> --approve <vN> | --reject <vN>]`
- `ai-workflow prompts eval <role/task> [--dry-run] [--runner-cmd <cmd>] [--record]`
- `ai-workflow prompts check-boundary <base-ref>` (enforces writes stay strictly inside `prompts/**`)

## Domain & Role Audit Prompts

- `reviewer/cloud-iac-audit`: read-only OpenTofu/Kubernetes/Helm security, OIDC, IAM, HA/DR, and FinOps audit (`plan` mode).
- `reviewer/perf-sre-review`: read-only N+1 query, profiling, Core Web Vitals, load-test trigger, and SLI/SLO/PII audit (`plan` mode).
- `reviewer/data-migration-review`: read-only expand-and-contract DB migration, lock safety, backup drill, and PII retention audit (`plan` mode).
