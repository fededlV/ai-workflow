# Handoff: `token-budget-reform`

- **Change ID:** `token-budget-reform`
- **Tier:** `Tier 3 (Critical)`
- **Current Phase:** `Completed` (T1–T4 executed, `tests/run_all.sh` green, cross-vendor adversarial review completed)

---

## Baseline vs Post-Reform Measurements (`2026-11-27`)

| Surface | Pre-Reform | Post-Reform | Reduction |
| :--- | ---: | ---: | ---: |
| Antigravity global always-loaded (`~/.gemini/GEMINI.md` + `~/.gemini/config/rules/*.md`) | 54,733 B (~13,653 tok) | **4,666 B (~1,167 tok)** | **-91.5%** |
| Claude Code (`~/.claude/CLAUDE.md`) | 96,105 B (~23,996 tok, 637 lines) | **4,823 B (~1,206 tok, 55 lines)** | **-95.0%** |

## Sessions & Verification Log

- **Spec Author:** Antigravity (`2026-11-27`) — drafted `spec.md`, `tasks.md`, `handoff.md`.
- **Spec-Challenge (Cross-Vendor):** Waived by human (`fede`, `2026-11-27`) after reviewing `spec.md` directly (Claude CLI OAuth was expired at draft time; re-authenticated for post-build adversarial review).
- **Human Approval:** `Approved` by `fede` (`2026-11-27`).
- **Backup Location:** `~/.ai-setup-backup/20261127-token-budget-reform/` (`gemini-rules/gentle-ai-*.md`, `CLAUDE.md`, `state.json`).
- **Adversarial Verifier (Claude, read-only `--permission-mode plan`):** `CONDITIONAL PASS` across S1–S5; governance blocker resolved (waiver + backup + verification logged here) and `tests/verify_budgets.py` hardened with explicit `<!-- gentle-ai:` canary and broken-symlink guard.
