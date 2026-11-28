# Operational Runbook

## Triage & Diagnostics
1. Verify liveness (`/healthz`) and dependency readiness (`/readyz`) across instances.
2. Inspect structured JSON logs filtered by `correlation_id` and recent error-rate / latency dashboards.
3. Check recent deployments, config/feature-flag flips, and upstream dependency status.

## Mitigation & Rollback
1. **Immediate mitigation:** Shift traffic, shed non-critical load, or disable the offending feature flag.
2. **Rollback:** Redeploy the last known-good immutable container digest; verify `/readyz` returns `200` and error burn stops.
3. **Escalation:** Declare an incident per `docs/sre/incident-response.md` if impact exceeds `SEV2` thresholds.
