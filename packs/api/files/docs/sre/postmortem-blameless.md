# Blameless Postmortem

> Focus on systemic causes, detection gaps, and resilience improvements — never individual blame.

## Timeline
| Timestamp (UTC) | Event / Signal | Action Taken |
| :--- | :--- | :--- |
| `YYYY-MM-DD HH:MM` | Initial symptom alert fired | On-call acknowledged |
| `YYYY-MM-DD HH:MM` | Mitigation / rollback applied | Impact ended |

## Contributing Factors
- **Detection:** Why was the issue noticed when it was (and could an SLO alert catch it sooner)?
- **Design / Process:** Which missing guardrail, test, or capacity limit enabled the failure?

## Action Items
| Priority | Action | Owner | Target Date | Tracking Issue |
| :--- | :--- | :--- | :--- | :--- |
| `P1` | Add regression test / circuit breaker | `<owner>` | `YYYY-MM-DD` | `#` |
