# Handoff: `token-budget-reform`

- **Change ID:** `token-budget-reform`
- **Tier:** `Tier 3 (Critical)`
- **Current Phase:** `Specification (Draft)` — awaiting cross-vendor Spec-Challenge and explicit human `Status: Approved` in `specs/token-budget-reform/spec.md`.

---

## Baseline Measurements (Pre-Reform, `2026-11-27`)

| Surface | Lines | Bytes | Est. Tokens (~chars/4) |
| :--- | ---: | ---: | ---: |
| Antigravity global always-loaded (`~/.gemini/GEMINI.md` + 4 `gentle-ai-*-part1/persona/engram.md`) | 490 | 54,733 | ~13,653 |
| Antigravity global + 2 conditional `part2` rules | 633 | 75,703 | ~18,889 |
| Claude Code (`~/.claude/CLAUDE.md`) | 637 | 96,105 | ~23,996 |

## Target Measurements (Post-Reform)

| Surface | Target Cap | Est. Tokens | Reduction |
| :--- | ---: | ---: | ---: |
| Antigravity global (`GEMINI.md` + `ai-workflow-01-persona.md` + `ai-workflow-02-engram.md`) | `<= 10,000 B` | `<= 2,500` (~1,350 expected) | ~84%–90% |
| Claude Code (`~/.claude/CLAUDE.md`) | `<= 10,000 B` | `<= 2,500` (~1,350 expected) | ~90%–94% |

## Sessions & Verification Log

- **Spec Author:** Antigravity (`2026-11-27`) — drafted `spec.md`, `tasks.md`, `handoff.md`.
- **Spec-Challenge (Cross-Vendor):** `Blocked — Claude CLI OAuth expired (run 'claude auth login')`
- **Human Approval:** `<pending>`
- **Backup Location:** `<pending>`
- **Adversarial Verifier:** `<pending>`
