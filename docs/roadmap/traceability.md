# Full Traceability Matrix (`traceability.md`)

- **Date:** `2026-11-27`
- **Total IDs Tracked:** **46** (`P-01..P-09` [9], `A-01..A-06` [6], `B-01..B-10` [10], `C-01..C-13` [13], `D-01..D-04` [4], `E-01..E-04` [4])
- **Uncovered `CONFIRMED`/`PARTIAL` IDs:** **0**

---

## Phase 0 — Global Audit Pending Items (`P-01`..`P-09`)

| ID | Verification Status | Assigned Spec / Phase | Slices | Release |
| :--- | :--- | :--- | :--- | :--- |
| `P-01` | `PARTIAL` (literal `API_KEY` in one Gemini project JSON) | Phase 0 Hygiene + `002-doctor-and-agent-secret-hygiene` | `002:T1–T2` | Phase 0 / `v2.6` |
| `P-02` | `ALREADY-DONE` | Guarded in `002-doctor-and-agent-secret-hygiene` | `002:T2` | `v2.6` (regression guard) |
| `P-03` | `CONFIRMED` (Engram duplicated in Claude Code) | Phase 0 Hygiene + `002-doctor-and-agent-secret-hygiene` | `002:T2` | Phase 0 / `v2.6` |
| `P-04` | `ALREADY-DONE` | Guarded in `002-doctor-and-agent-secret-hygiene` | `002:T2` | `v2.6` (regression guard) |
| `P-05` | `ALREADY-DONE` | Guarded in `002-doctor-and-agent-secret-hygiene` | `002:T2` | `v2.6` (regression guard) |
| `P-06` | `PARTIAL` (105 skills in Antigravity, semantic overlaps) | Phase 0 Hygiene + `002` + `013-workflow-telemetry-and-context-guard` | `002:T2`, `013:T1` | Phase 0 / `v2.6` / `v3.x` |
| `P-07` | `NOT-APPLICABLE` (superseded by ADR-0001) | None | — | — |
| `P-08` | `PARTIAL` (prose-only, no `PreToolUse` hook yet) | `003-mechanical-enforcement-and-hooks` | `003:T1–T3` | `v2.6` |
| `P-09` | `ALREADY-DONE` / `PARTIAL` (`installed_agents: []`; optional binary update `4.5.0→5.1.0`) | Phase 0 Hygiene (human-owned decision) | — | Phase 0 |

---

## Section A — Workflow Architecture (`A-01`..`A-06`)

| ID | Status | Assigned Spec | Slices | Tier | Release |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `A-01` | `CONFIRMED` | `specs/004-brownfield-entry-modes/spec.md` | `004:T1–T3` | Tier 2 | `v2.7` |
| `A-02` | `CONFIRMED` | `specs/007-packs-and-profiles/spec.md` | `007:T1–T3` | Tier 3 | `v3.0` |
| `A-03` | `CONFIRMED` | `specs/001-command-contract-and-spec-nfr/spec.md` | `001:T1, T3` | Tier 2 | `v2.6` |
| `A-04` | `CONFIRMED` | `specs/003-mechanical-enforcement-and-hooks/spec.md` | `003:T1–T3` | Tier 3 | `v2.6` |
| `A-05` | `CONFIRMED` | `specs/002-doctor-and-agent-secret-hygiene/spec.md` | `002:T2–T3` | Tier 3 | `v2.6` |
| `A-06` | `CONFIRMED` | `specs/007-packs-and-profiles/spec.md` | `007:T3` | Tier 3 | `v3.0` |

---

## Section B — Roles (`B-01`..`B-10`)

| ID | Status | Assigned Spec | Slices | Tier | Release |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `B-01` | `CONFIRMED` | `specs/009-expanded-sdlc-roles/spec.md` | `009:T1` | Tier 3 | `v3.0` |
| `B-02` | `CONFIRMED` | `specs/005-testing-threat-modeling-and-evals/spec.md` | `005:T1` | Tier 2 | `v2.7` |
| `B-03` | `PARTIAL` | `specs/009-expanded-sdlc-roles/spec.md` | `009:T1` | Tier 3 | `v3.0` |
| `B-04` | `CONFIRMED` | `specs/005-testing-threat-modeling-and-evals/spec.md` | `005:T2` | Tier 2 | `v2.7` |
| `B-05` | `CONFIRMED` | `specs/008-devops-ci-containers-and-dev-env/spec.md` | `008:T1–T3` | Tier 3 | `v3.0` |
| `B-06` | `PARTIAL` | `specs/011-observability-sre-and-performance/spec.md` | `011:T1–T2` | Tier 2 | `v3.x` |
| `B-07` | `PARTIAL` | `specs/012-api-data-docs-and-lifecycle/spec.md` | `012:T1` | Tier 3 | `v3.x` |
| `B-08` | `CONFIRMED` | `specs/012-api-data-docs-and-lifecycle/spec.md` | `012:T2` | Tier 3 | `v3.x` |
| `B-09` | `CONFIRMED` | `specs/008-devops-ci-containers-and-dev-env/spec.md` | `008:T3` | Tier 3 | `v3.0` |
| `B-10` | `PARTIAL` | `specs/006-devsecops-pipeline-and-supply-chain/spec.md` | `006:T1–T3` | Tier 3 | `v2.6` / `v3.0` |

---

## Section C — SDLC Phases (`C-01`..`C-13`)

| ID | Status | Assigned Spec | Slices | Tier | Release |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `C-01` | `CONFIRMED` | `specs/001-command-contract-and-spec-nfr/spec.md` | `001:T2–T3` | Tier 2 | `v2.6` |
| `C-02` | `CONFIRMED` | `specs/008-devops-ci-containers-and-dev-env/spec.md` | `008:T1` | Tier 3 | `v3.0` |
| `C-03` | `CONFIRMED` | `specs/006-devsecops-pipeline-and-supply-chain/spec.md` | `006:T2` | Tier 3 | `v2.6` |
| `C-04` | `CONFIRMED` | `specs/005-testing-threat-modeling-and-evals/spec.md` | `005:T2` | Tier 2 | `v2.7` |
| `C-05` | `CONFIRMED` | `specs/006-devsecops-pipeline-and-supply-chain/spec.md` | `006:T1, T3` | Tier 3 | `v2.6` (Stg 1) / `v3.0` (Stg 2–3) |
| `C-06` | `CONFIRMED` | `specs/008-devops-ci-containers-and-dev-env/spec.md` | `008:T3` | Tier 3 | `v3.0` |
| `C-07` | `CONFIRMED` | `specs/008-devops-ci-containers-and-dev-env/spec.md` | `008:T2` | Tier 3 | `v3.0` |
| `C-08` | `CONFIRMED` | `specs/010-cloud-iac-and-finops/spec.md` | `010:T1–T3` | Tier 3 | `v3.x` |
| `C-09` | `CONFIRMED` | `specs/011-observability-sre-and-performance/spec.md` | `011:T1` | Tier 2 | `v3.x` |
| `C-10` | `CONFIRMED` | `specs/011-observability-sre-and-performance/spec.md` | `011:T2` | Tier 2 | `v3.x` |
| `C-11` | `CONFIRMED` | `specs/012-api-data-docs-and-lifecycle/spec.md` | `012:T1` | Tier 3 | `v3.x` |
| `C-12` | `CONFIRMED` | `specs/012-api-data-docs-and-lifecycle/spec.md` | `012:T2` | Tier 3 | `v3.x` |
| `C-13` | `CONFIRMED` | `specs/012-api-data-docs-and-lifecycle/spec.md` | `012:T2` | Tier 3 | `v3.x` |

---

## Section D — AI Agent Security (`D-01`..`D-04`)

| ID | Status | Assigned Spec | Slices | Tier | Release |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `D-01` | `CONFIRMED` | `specs/009-expanded-sdlc-roles/spec.md` | `009:T3` | Tier 3 | `v3.0` |
| `D-02` | `PARTIAL` | `specs/009-expanded-sdlc-roles/spec.md` | `009:T2` | Tier 3 | `v3.0` |
| `D-03` | `CONFIRMED` | `specs/002-doctor-and-agent-secret-hygiene/spec.md` | `002:T1–T2` | Tier 3 | `v2.6` |
| `D-04` | `PARTIAL` | `specs/009-expanded-sdlc-roles/spec.md` | `009:T2` | Tier 3 | `v3.0` |

---

## Section E — Meta: Measurement & Verification (`E-01`..`E-04`)

| ID | Status | Assigned Spec | Slices | Tier | Release |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `E-01` | `CONFIRMED` | `specs/005-testing-threat-modeling-and-evals/spec.md` | `005:T3` | Tier 2 | `v2.7` |
| `E-02` | `CONFIRMED` | `specs/013-workflow-telemetry-and-context-guard/spec.md` | `013:T2` | Tier 2 | `v3.x` |
| `E-03` | `CONFIRMED` | `specs/013-workflow-telemetry-and-context-guard/spec.md` | `013:T1` | Tier 2 | `v3.x` |
| `E-04` | `PARTIAL` | Cross-cutting in all specs (`001`..`013`) + master gate in `013` | All specs `tests/test_*.sh` | Tier 2 | `v2.6`–`v3.x` |
