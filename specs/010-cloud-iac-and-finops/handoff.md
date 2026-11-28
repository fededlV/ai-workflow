# Handoff Log: `010-cloud-iac-and-finops`

- **Spec:** `specs/010-cloud-iac-and-finops/spec.md`
- **Tasks:** `specs/010-cloud-iac-and-finops/tasks.md`
- **Current Phase:** `Build`
- **Created:** `2026-11-28`

---

## 1. Handoff Status

- **Spec Status:** `Approved` (by `fede`, `2026-11-28`)
- **Completed Tasks:** `T1a`, `T1b`, `T2`, `T3`, `Adversarial Diff Review (B1–B5 hardened with regression tests)`
- **Pending Tasks:** `None (Release v3.x Wave 1 Complete)`

---

## 2. Spec-Challenge & Review Notes

- **Round 1 (`2026-11-28`, Claude Code `architect/spec-challenge`):** Verdict `NOT READY FOR APPROVAL` on initial draft (`5B / 7I / 4M` combined with `011`). All `B1`–`B4`, `I1`–`I3`, `I5`–`I6`, `M1`, `M4` addressed.
- **Round 2 (`2026-11-28`, Claude Code `architect/spec-challenge`):** Confirmed all Round 1 items closed; caught `R2-B1` (raw-text backstop narrowing must guard against `echo 'tofu apply' | sh` pipe-to-shell bypass and widen malformed-input fallback), `I-R2-1` (full verb matrix in `S10.1`), `I-R2-2` (`terragrunt run --all`, `tofu -chdir=infra state rm x`), `I-R2-3` (container image/entrypoint parsing rule + explicit `docker compose run`/`docker exec` out-of-scope), `I-R2-4` (human gate note for editing self-protected `hooks/pre-tool-guard.py` in `T1a`), and `M-R2-1` (concrete OIDC & zero-static-key regex checks in `S10.3`). All Round 2 findings resolved in `spec.md`, `tasks.md`, and `handoff.md`.

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Spec-Challenge R1` | `claude` | `claude-opus` | `-` | `main (read-only)` | `2026-11-28` |
| `Spec-Challenge R2` | `claude` | `claude-opus` | `-` | `main (read-only)` | `2026-11-28` |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Spec-Challenge R1` | `architect/spec-challenge@v1` | `-` | `claude` | `-` | `5B / 7I / 4M (combined 010+011)` |
| `Spec-Challenge R2` | `architect/spec-challenge@v1` | `-` | `claude` | `-` | `2B / 4I / 3M (combined 010+011)` |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-11-28` | `antigravity` | Export GitLab drift CI as `ci/gitlab-infra-drift.yml` (include snippet) instead of `.gitlab-ci.yml` | Prevents pack export collision with `packs/core/files/.gitlab-ci.yml` enforced by `validate_schemas.py` | `I2` |
| `2026-11-28` | `antigravity` | Keep `infra` pack strictly opt-in (`--packs infra` or `.ai-workflow.yml`) | Keeps `+0` files and `+0` context overhead on non-infra repos without mutating `bin/lib/detect_packs.py` | `M1` |
| `2026-11-28` | `antigravity` | Skip raw-text IaC backstop ONLY for unpiped `echo`/`printf`/`git` and read-only IaC `plan`, while widening backstop for malformed input | Eliminates `plan -destroy` and commit-message false positives without re-opening `echo 'tofu apply' \| sh` or malformed-JSON bypasses | `R2-B1` |
| `2026-11-28` | `antigravity` | Explicitly require human apply or human-authorized `AI_WORKFLOW_ENFORCE=off` for `T1a` (`hooks/pre-tool-guard.py`) | Respects the live hook's self-protection invariant (`hooks/pre-tool-guard.py:20`) | `I-R2-4` |
