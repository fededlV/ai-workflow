# SLI / SLO Specification

## SLIs & SLOs
- **Availability SLI:** Proportion of non-5xx HTTP responses over total valid requests (target SLO: `99.9%` over a 30-day rolling window).
- **Latency SLI:** Proportion of requests completing within the spec NFR p95 budget (e.g., `p95 <= 300ms` over 30 days).
- **Correctness / Freshness SLI:** Domain-specific data or job completion accuracy target.

## Error Budget Policy
- Monthly error budget = `100% - SLO` (e.g., `43.2 min/month` at `99.9%`).
- **Burn > 50%:** Prioritize reliability and defect reduction over new feature launches.
- **Burn >= 100%:** Freeze non-emergency feature deploys until reliability posture is restored and postmortem action items are closed.

## Symptom-Based Alerts
- Page on user-visible symptoms (multi-window burn-rate alerts: `2%` budget in 1h or `5%` in 6h), not transient CPU spikes.
- Every paging alert MUST link directly to a `docs/sre/runbook.md` section.
