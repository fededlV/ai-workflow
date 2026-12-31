# Mechanical Enforcement Matrix (`docs/enforcement-matrix.md`)

Maps every clause in `GLOBAL_RULES.md` to its enforcement layer per **ADR 0004** and **Spec 003**:

| Rule (`GLOBAL_RULES.md`) | Layer 1: Agent `PreToolUse` | Layer 2: Git Hook (`commit-guard.sh`) | Layer 3: CI Gate Template | Layer 4: Prose Only |
| :--- | :--- | :--- | :--- | :--- |
| No `--yolo` / `--dangerously-skip-permissions` | **DENY** (`pre-tool-guard.py`) | — | — | Backup |
| No `gentle-ai review mode enable\|disable` | **DENY** (`pre-tool-guard.py`) | — | — | Backup |
| No `tofu`/`terraform apply\|destroy`, `pulumi up\|destroy` | **DENY** (`pre-tool-guard.py`) | — | Protected prod env | Backup |
| Self-protection of hooks & settings files | **DENY** (`pre-tool-guard.py`) | — | — | — |
| Human authorization for `git push` | **ASK** (`pre-tool-guard.py`) | — | Branch protection | Backup |
| Tier 2/3 High-Risk edits require `Status: Approved` spec | **WARN → DENY** (`pre-tool-guard.py`) | — | **FAIL** (`ci-spec-gate.py`) | Backup |
| Human authorization to install hooks or force a review round | **ASK** (`pre-tool-guard.py`) | — | — | Backup |
| Tier 3 Spec-Challenge and audit; Tier 2 audit (specs with `Review Gate: auto`) | **BLOCK STOP** in Claude Code and Antigravity (`review_gate.py`, `Stop` hook, fail-open) | — | — | Other specs |
| Specialist auditors for sensitive paths, at most two per audit | `ai-workflow review audit` selects them (`specialists.py`, `policies/review-specialists.json`); `spec lint` checks the names in the spec (`SL15`) | — | — | Other domains |
| Human confirmation of a Tier 3 audit by the author's own vendor | **ASK** for `review confirm --force-same-vendor` (`pre-tool-guard.py`); `spec phase <slug> Complete` refuses without it | — | — | Backup |
| Continuous build of approved tasks, and fixes after `NOT_READY` or `FAIL` (`Review Gate: auto`) | **BLOCK STOP** for the session that owns the spec, at most 8 times per turn (`review_gate.py`) | — | — | Other sessions and specs |
| Reviewers are read-only | `ai-delegate` `plan` mode: no shell for `gemini`; only `Read`, `Grep`, `Glob` for `claude` | — | — | Backup |
| Durable decisions saved to Engram | Automatic per verdict and closure (`engram_sync.py`); `Stop` reminder after unsaved commits (Claude Code only) | — | — | Backup |
| Conventional Commits (exempting Merge/Revert/`fixup!`/`squash!`) | — | **FAIL** (`commit-msg`) | PR check | Backup |
| Slice `<= 400` authored changed lines | — | **FAIL** (`pre-commit`) | PR size check | Backup |
| Secret hygiene (no committed literals) | `permissions.deny` | `specs/006` (`gitleaks`) | `specs/006` Stage 1 | Backup |
| SOLID, YAGNI, Resume Test, behavioral test quality | — | — | — | **Prose + Verifier** |

`pre-tool-guard.py` stops mistakes and forgotten rules; it is not a sandbox. The amendment of [ADR 0004](adr/0004-dual-agent-mechanical-enforcement.md) for `specs/034-guard-multiline-commands` describes its two readers, of which the stricter decision wins, and lists the forms that it does not recognize.
