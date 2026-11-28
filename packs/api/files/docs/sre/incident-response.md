# Incident Response Playbook

## Severity Matrix (SEV1–SEV4)
| Severity | Customer Impact | Response SLA | Update Cadence |
| :--- | :--- | :--- | :--- |
| **SEV1** | Complete outage or data-loss / security breach | Immediate (`< 15m`) | Every 30 min |
| **SEV2** | Major feature degraded or SLO burn alert firing | `< 30m` | Every 1 hour |
| **SEV3** | Partial degradation with workaround | Next business day | Daily |
| **SEV4** | Minor bug / cosmetic issue | Normal backlog | Sprint triage |

## Roles & Communications
- **Incident Commander (IC):** Owns triage coordination, scope decisions, and escalation.
- **Operations Lead:** Executes diagnostics, mitigation, and rollback steps from `docs/sre/runbook.md`.
- **Comms Lead:** Publishes status updates to stakeholders and schedules the blameless postmortem (`docs/sre/postmortem-blameless.md`) within 48h for SEV1/SEV2.
