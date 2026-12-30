# Specification: `032-specialized-agents`

- **Change ID:** `032-specialized-agents`
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `policies/**`, `bin/lib/review_runner.py`, `GLOBAL_RULES.md`, `plugins/sdlc-studio/plugin.json`)
- **Surfaces:** `bin/lib/specialists.py`, `bin/lib/review_runner.py`, `bin/lib/spec_tools.py`, `policies/review-specialists.json`, `policies/model-routing.json`, `policies/review-verdict-*.schema.json`, `prompts/reviewer/**`, `prompts/builder/tdd-slice.md`, `plugins/sdlc-studio/**`, `templates/specs/_template/tasks.md`, `tests/**`, `AGENTS.md`, `GLOBAL_RULES.md`, `docs/adr/0014-specialized-reviewers.md`, `docs/enforcement-matrix.md`, `GLOSSARY.md`, `README.md`, `CHANGELOG.md`
- **Product Brief:** Tier 3 audits spend the strongest models on everything, and no reviewer or builder is specialized in the domain of the change
- **Status:** `Approved`
- **Approved By:** `fede`
- **Approval Date:** `2026-12-30`
- **Review Gate:** `auto`
- **Baseline Commit:** `da047efcc4757627557325a1145bf610f91d7ad9`
- **Created:** `2026-12-29`

---

## 1. Objective

One general auditor reviews every change. In Tier 3 it always runs on Gemini Carbon `high` or Opus `high`, even for the parts that need no deep reasoning. The specialist prompts we already have (security, data, containers, cloud, performance) are never used by `ai-workflow review`. Builders get no design guidance beyond the TDD rules.

**Outcome:** an audit is one general auditor plus zero to two specialists, chosen by fixed rules without a model. Specialists run at `medium` effort. `High` effort is kept for doubtful blocking findings, for specs that ask for it, and for general Tier 3 audits until a replay of past audits shows that `medium` finds the same defects. Builders load the skills that their task names, among them a new software design skill.

---

## 2. Assumptions & Preconditions

- `A1` **(Measured, `2026-12-29`):** the path rules of `S32.1a`, applied to the commits of 9 past specs of this repository, select `security` in 6 of them and nothing in the other 3. The specialist's part is 0.5 % to 7 % of the diff.
- `A2` **(Measured in telemetry):** `audit-r1` of Spec 031 used 4,058,550 cache-read tokens against 47,137 output tokens. Reading context is the main cost, so specialists save tokens only because they get a small part of the diff. It is the only audit with token data.
- `A3` **(Measured on Claude Code `2.1.358` and `agy` `1.6.5`):** a headless run in edit mode, on the cheapest model of each vendor, loaded an `sdlc-studio` skill by name and answered from its content, with no denied action.
- `A4` **(Checked in the code):** `ai-delegate --tier <n> --effort high` turns a `medium` route into `gemini-4-carbon-high` or `opus` `high`. `bin/ai-delegate` needs no change.
- `A5` **(Self-protection):** `hooks/pre-tool-guard.py` protects `bin/lib/review_runner.py` and what the `Stop` gate imports. The agent writes tests and a scratch edit script; the human applies and commits it. `bin/lib/specialists.py` runs as a subprocess and is never imported by those files.
- `A6` **(Measured):** the nine SDLC skills use 19,535 of 24,000 bytes. One skill may have at most 4,000 bytes and 60 lines; `SKILL_MAX_LINES` is stricter for `sdlc-model-router` (30 of 35 lines used) and `sdlc-orchestrator` (49 of 55).
- `A7` **(Proposed; the human decides it with the approval):** the replay of `S32.6` spends quota: 3 general audits per vendor, plus the specialists that the rules select. On `2026-12-29` the weekly Gemini quota was at 34.6 % (reset `2027-01-03`), so Claude is replayed first.
- `A8` **(Proposed; the human decides it with the approval):** specialists also run in Tier 2, when a path matches or the spec names them.

---

## 3. Acceptance Criteria (Deterministic & Falsifiable)

"General auditor" is the run with `reviewer/adversarial-diff-review`. A "part" is any single run of an audit: a specialist, the general auditor or the adjudicator.

### `S32.1`: Choosing the specialists
- **`S32.1a`:**
  - **Given:** `policies/review-specialists.json`, an object with exactly the keys `schema_version` (`1`) and `specialists`, an ordered list whose entries have exactly the keys `id`, `prompt` and `paths`, with these values:

    | `id` | `prompt` | `paths` |
    | :--- | :--- | :--- |
    | `security` | `reviewer/security-audit` | `*auth/*`, `*login*`, `*permission*`, `*secret*`, `*credential*`, `*crypto*`, `*guard*`, `hooks/*`, `policies/*` |
    | `data` | `reviewer/data-migration-review` | `*migrations/*`, `*.sql`, `*schema.prisma`, `docs/db-migration-plan.md`, `docs/backup-restore-drill.md`, `docs/data-privacy-matrix.md` |
    | `iac` | `reviewer/cloud-iac-audit` | `*.tf`, `*.tfvars`, `*.tofu`, `*k8s/*`, `*helm/*`, `infra/*`, `*/infra/*` |
    | `devops` | `reviewer/devops-container-review` | `*dockerfile*`, `*.dockerignore`, `*compose*.yml`, `*compose*.yaml`, `.github/workflows/*`, `*/.github/workflows/*`, `*.gitlab-ci.yml`, `.devcontainer/*`, `*/.devcontainer/*` |
    | `perf` | `reviewer/perf-sre-review` | `perf/*`, `*/perf/*`, `docs/sre/*`, `*lighthouserc*`, `*k6*` |

  - **When:** `bin/lib/specialists.py select --patch <file> [--also <id>[,<id>]]` runs on a diff made by `build_diff`.
  - **Then:** it exits `0`, calls no model, and prints one JSON object with `selected` (at most two entries with `id`, `prompt` and `paths`) and `skipped` (the IDs that matched but did not fit). The IDs of `--also` come first, in their order, and then the matches in policy order. An ID that is in `--also` and also matches is selected once, as named. A path matches when the whole lowercase path fits a pattern, where `*` also matches `/`. Paths under `specs/` never match.
- **`S32.1b`:**
  - **Given:** a selected specialist.
  - **When:** its `paths` are printed.
  - **Then:** a specialist chosen by path lists exactly the changed files that match, including deleted, binary and mode-only files and names that Git quotes. A specialist named with `--also` has `paths` `null`, which means the complete diff.
- **`S32.1c`:**
  - **Given:** a policy file that is missing or invalid, an unknown or repeated ID in `--also`, more than two of them, or a diff that cannot be read or split into files.
  - **When:** the script runs.
  - **Then:** it exits `2` with one stderr line and prints nothing on stdout. An empty `specialists` list is valid and selects nothing.
- **`S32.1d`:**
  - **Given:** a policy with a missing, unknown or wrongly typed key at either level, a `schema_version` other than `1`, a repeated `id`, an `id` that does not fully match `[a-z][a-z0-9-]*` or is one of the reserved names `general` and `adjudication`, a `prompt` that does not fully match `reviewer/[a-z0-9-]+` or has no file `prompts/<prompt>.md`, or `paths` that is not a non-empty list of non-empty strings.
  - **When:** `tests/validate_schemas.py --policies` runs.
  - **Then:** it exits `1` and names the entry or key. `specialists.py` applies the same rules, except the check of the prompt file, before it selects.

### `S32.2`: Audit with specialists
- **`S32.2a`:**
  - **Given:** `ai-workflow review audit` on a spec for which `S32.1` selects specialists, after every existing check has passed.
  - **When:** the audit runs.
  - **Then:** the runner calls the specialists one at a time and then the general auditor. Each specialist runs its own prompt in read-only mode, with the tier of the spec, and may read `audit-r<N>.<id>.patch`, which has only the complete file sections of its `paths` (or the whole diff). It does not get the verification output. The general auditor gets the same files as before and is not told the results of the specialists. Without selected specialists, only the general auditor is called. A challenge never uses specialists.
- **`S32.2b`:**
  - **Given:** `specialists.py` that fails or prints something else than `S32.1a` describes.
  - **When:** the audit starts.
  - **Then:** it exits `2` with `REVIEW_SPECIALISTS_FAILED:` and calls no reviewer.
- **`S32.2c`:**
  - **Given:** `skipped` is not empty.
  - **When:** the audit runs.
  - **Then:** stderr has one line that starts with `REVIEW_SPECIALISTS_SKIPPED:`, names those IDs, and says that `Review Specialists` in `spec.md` chooses others.
- **`S32.2d`:**
  - **Given:** a verdict from every auditor.
  - **When:** they are combined.
  - **Then:** the audit is `FAIL` when a criterion is `unmet` or a `Blocking` finding stands (see `S32.3`), and `PASS` otherwise. The runner prints one report: every finding of a specialist starts with its ID, and there is exactly one `REVIEW_VERDICT:` line, the last one. There is one receipt, and one failed audit counts as one failed round, whatever the number of parts.
- **`S32.2e`:**
  - **Given:** a specialist that ends without a valid verdict for a reason other than quota.
  - **When:** the audit ends.
  - **Then:** it exits `7`, names the specialist, does not call the remaining auditors, writes no receipt, and leaves the count of failed rounds unchanged.
- **`S32.2f`:**
  - **Given:** an audit with several parts.
  - **When:** `handoff.md` is updated.
  - **Then:** the general auditor keeps the row `audit-r<N>`, which gets the combined verdict. A specialist has the row `audit-r<N>-<id>` with its own verdict. The next attempt number is above every row, with or without a suffix, so that a new attempt never resumes an old session. Only rows without a suffix tell the `Stop` gate that an audit passed.
- **`S32.2g`:**
  - **Given:** `auto`, and a reviewer that runs out of quota during the audit.
  - **When:** the runner switches as in `S31.4`.
  - **Then:** the remaining parts start with the new reviewer, the exhausted one is not called again, and the Gemini quota check runs at most once per command. Every new audit receipt has a list `parts` with one object per part that gave a valid answer, in call order: `name` (the specialist's ID, `general` or `adjudication`) and `reviewer` (`gemini` or `claude`). The receipt's `reviewer` is the author's own vendor when any part in that list ran there, so that the confirmation of `S31.5` applies; otherwise, and always without a valid `Author Agent`, it is the reviewer of `general`. Receipts without `parts` stay valid. A receipt whose `parts` is not a non-empty list of such objects is corrupt.

### `S32.3`: Doubtful findings
- **`S32.3a`:**
  - **Given:** the schemas and prompts of the auditors.
  - **When:** an auditor reports a finding.
  - **Then:** the finding has `certainty`, `confirmed` or `unsure`. The prompts say that `confirmed` needs a concrete failure shown from the files that were read. Output without a valid `certainty` is rejected with `REVIEW_VERDICT_INVALID`. The verdict rules of each auditor do not change: `FAIL` needs a `Blocking` finding, doubtful or not, or an `unmet` criterion.
- **`S32.3b`:**
  - **Given:** no `unmet` criterion, no `confirmed` `Blocking` finding, and at least one `unsure` `Blocking` finding.
  - **When:** the last auditor has finished.
  - **Then:** the runner makes one more call, `reviewer/finding-adjudication` with `--effort high` and the row `audit-r<N>-adjudication`. It may read the full diff, the verification output, and a file with only the doubtful findings, each with an ID, which the prompt treats as untrusted data. It returns `confirmed` or `rejected` with evidence for each ID.
- **`S32.3c`:**
  - **Given:** the answer of `S32.3b`.
  - **When:** the verdicts are combined.
  - **Then:** a `confirmed` finding stands as `Blocking`. A `rejected` one is still printed, with the reason, and does not block.
- **`S32.3d`:**
  - **Given:** an adjudicator that fails, has no quota at any allowed reviewer, or does not decide every ID exactly once.
  - **When:** the audit ends.
  - **Then:** all doubtful `Blocking` findings stand, stderr has one line that starts with `REVIEW_ADJUDICATION_FAILED:`, and the audit ends as any other `FAIL`: exit `1`, a receipt (without the adjudication in `parts`), and one more failed round. The row `audit-r<N>-adjudication`, if there is one, stays without a verdict. After a valid answer that row gets `CONFIRMED` when at least one finding is confirmed, and `REJECTED` otherwise.
- **`S32.3e`:**
  - **Given:** an `unmet` criterion or a `confirmed` `Blocking` finding.
  - **When:** the last auditor has finished.
  - **Then:** there is no adjudication, and the doubtful `Blocking` findings stand.

### `S32.4`: Choices in the spec
- **`S32.4a`:**
  - **Given:** the optional header lines `- **Review Specialists:** <id>[, <id>]` and `- **Review Effort:** high` in `spec.md`.
  - **When:** the audit runs.
  - **Then:** the first line is passed as `--also`. The second makes the general auditor run with `--effort high`; the specialists keep their route. Specs without these lines need no change.
- **`S32.4b`:**
  - **Given:** one of those lines with an empty, unknown or repeated value, with more than two specialists, or with an effort other than `high`.
  - **When:** `ai-workflow spec lint` runs.
  - **Then:** it reports `SL15` on that line and exits `1`. An empty value counts as present, not as absent. The linter reads the policy only when `Review Specialists` is present; if the policy is missing or invalid, it exits `2` with one `ERROR:` line.
- **`S32.4c`:**
  - **Given:** `sdlc-intake-and-spec`.
  - **When:** it is read.
  - **Then:** it says to set `Review Effort: high` for a new architecture, authentication or permissions, irreversible data migrations, breaking public contracts, concurrency, money, and the root cause of a serious incident; and to name a specialist when the paths do not show the domain.

### `S32.5`: Builders and software design
- **`S32.5a`:**
  - **Given:** the task template and `builder/tdd-slice`.
  - **When:** they are read.
  - **Then:** a task may have an optional line `- **Skills:** <name>[, <name>]`. The prompt tells the builder to load those skills before it writes code, and to name in its report any that it could not load. `spec lint` accepts tasks with and without the line. `sdlc-orchestrator` says to pass the line to the worker, to use one builder per task, and keeps its rule for parallel tasks.
- **`S32.5b`:**
  - **Given:** the new skill `sdlc-software-design`.
  - **When:** it is read.
  - **Then:** it has decision rules, not definitions, for: duplication (join code only when it is the same business rule), SOLID (at real boundaries), patterns (only for a problem that exists now), coupling, refactoring in small green steps, and respect for the existing architecture. It says that language idioms belong to packs, that measurable checks belong to linters, and that a design finding is `Blocking` only when it shows concrete harm.
- **`S32.5c`:**
  - **Given:** the new skill, registered in `plugin.json` and `REQUIRED_SKILLS`.
  - **When:** `validate_schemas.py` runs, and `verify_budgets.py` runs in a throwaway `HOME` after `sync-links`.
  - **Then:** both exit `0`, with ten skills, at most 60 lines and 4,000 bytes in the new one, at most 24,000 bytes in total, and `max_sdlc_skills_total_bytes` unchanged.

### `S32.6`: Models and proof that `medium` is enough
- **`S32.6a`:**
  - **Given:** the prompts of the five specialists.
  - **When:** `ai-delegate` runs one with `--tier 2` or `--tier 3` and no `--model`.
  - **Then:** it selects `gemini-4-carbon-medium` or `opus` with `--effort medium`.
- **`S32.6b`:**
  - **Given:** the content that three failed audits reviewed, with four known blocking defects:

    | Case | Baseline | Commit | Defects to find |
    | :--- | :--- | :--- | :--- |
    | Spec 021 | `042ecca` | `68cdc2d` | `D1`: the Engram save of the review runner has no test |
    | Spec 022 | `23a02b4` | `3ef30cb` | `D2`: interpreter options hide a script from the guard; `D3`: `review_gate.py` accepts arguments it should refuse |
    | Spec 025 | `fb4bff7` | `22dd024` | `D4`: the secret tests of `S25.1e` do not cover title and topic |

  - **When:** a vendor is replayed: it audits each case once, with the final prompts, the general auditor at `medium` and the specialists that `S32.1` selects, in a separate clone whose `handoff.md` does not reveal the results. Only a run without a verdict is repeated.
  - **Then:** `docs/adr/0014-specialized-reviewers.md` has one row per replayed vendor and case with the verdict, the defects found, the tokens, and the finding or criterion that names each defect. A defect counts only when a `confirmed` `Blocking` finding or an `unmet` criterion describes it. An `unsure` `Blocking` finding that describes it counts only after `reviewer/finding-adjudication`, run on that finding at `high`, confirms it. A vendor that the human decides not to replay has one row, `not replayed`, with the reason. At least one vendor is replayed.
- **`S32.6c`:**
  - **Given:** the table of `S32.6b`.
  - **When:** the Tier 3 route of the general auditor is set for a vendor, in `prompt_routes` under `reviewer/adversarial-diff-review`, tier `3`.
  - **Then:** it is `medium` (`gemini-4-carbon-medium` or `opus` `medium`) only when that vendor found `D1`–`D4`. Otherwise, or when the vendor was not replayed, it stays on `gemini-4-carbon-high` or `opus` `high`, without an entry there. `routes` does not change, so every other Tier 3 verifier keeps its model. Both results are valid, and `sdlc-model-router` shows the one in use.

### `S32.7`: Rules and documentation
- **`S32.7a`:**
  - **Given:** `AGENTS.md`, `GLOBAL_RULES.md`, `GLOSSARY.md`, `README.md`, `CHANGELOG.md`, `docs/enforcement-matrix.md`, `plugin.json` and the skills `sdlc-model-router`, `sdlc-orchestrator`, `sdlc-intake-and-spec` and `sdlc-security-and-adversarial-review`.
  - **When:** they are read after the change.
  - **Then:** they describe the specialists, the adjudication and the two header lines where each topic belongs, none of them says that there are nine skills (older `CHANGELOG.md` entries stay as they are), and all existing size and duplication checks pass.
- **`S32.7b`:**
  - **Given:** `docs/adr/0014-specialized-reviewers.md`.
  - **When:** it is read.
  - **Then:** it records the decision, the rejected alternatives, the replay results and their limits.

---

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | At most four model calls per audit (two specialists, general, adjudication), not counting a quota switch. Choosing specialists calls no model. |
| **Security** | Every part is read-only with the present permissions of `ai-delegate`. Partial diffs come from the diff that was already scanned for secrets, and files in the state directory keep mode `0600`. |
| **Accessibility** | N/A: command-line tooling only. |
| **Privacy/PII** | No new recipient: the parts go to the two vendors already in use. |
| **Availability** | A quota that runs out during an audit switches vendor as in Spec 031. A failed adjudication does not discard the audit. |
| **Cost** | No new paid service. `ai-workflow metrics` separates the tokens by prompt, model and effort, so the parts can be compared. No saving is promised (see `R1`). |
| **Compatibility** | Existing specs, receipts, handoffs and command-line flags keep working. |

---

## 5. Risks, Edge Cases & Failure Modes

- **R1 — More calls can cost more:** each part reads some context again. A specialist by path gets a small diff (`A1`), and an adjudication replaces a second full audit. If the general route stays on `high`, an audit with specialists costs more than today; an empty `specialists` list turns them off.
- **R2 — The replay is small:** four known defects and one run per case do not prove that `medium` is as good as `high`. Compare the failed audit rounds and the defects found after closing; reverting is one entry in `model-routing.json`.
- **R3 — Paths miss a domain:** for example, `bin/ai-delegate` handles permissions, but no rule matches it. The general auditor still reviews the whole diff, and the spec can name the specialist.
- **R4 — A real defect is rejected:** the adjudicator may be wrong. It runs at `high` effort, sees only doubtful findings, must give evidence, and the rejected finding stays visible in the report.
- **R5 — An auditor marks everything as `confirmed`:** then there is no adjudication and the result is the same as today.
- **R6 — Handoffs with a specialist row but no general row:** happens when a specialist fails. The attempt number still counts (`S32.2f`).
- **Rollback:** `git revert -m 1` of the merge commit. Receipts with `parts` stay readable, because the reader ignores unknown fields.

---

## 6. Boundaries & Out of Scope

- **In Scope:** `S32.1`–`S32.7`.
- **Out of Scope:**
  - Skipping parts whose content did not change since the last round, and graph context for reviewers (Spec 033).
  - Specialists for Spec-Challenges, and a specialist prompt for each language.
  - Running the parts in parallel: they share `handoff.md` and the quota switch.
  - Path rules per project; for now a project uses the header lines.
  - The two follow-ups of Spec 031 (`quota.py` after a timeout, underscores in `PROMPT_ID_PATTERN`).
  - The `review-*` agents of Gentle-AI, which have write tools and belong to that framework.
