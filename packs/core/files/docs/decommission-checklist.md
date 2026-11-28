# End-of-Life Decommission Checklist

> Execute all destructive steps with explicit human authorization and record the final decision in an ADR.

## Decommission Steps
1. **Traffic & Consumers:** Confirm zero active production traffic and notify all downstream consumers prior to cut-off.
2. **Infrastructure Shutdown:** Scale workloads to zero and destroy cloud `infra` resources via human-approved OpenTofu/CI pipeline (never agent-executed).
3. **Secrets & Access:** Rotate and revoke all service accounts, OIDC roles, API keys, and `secrets` in Secrets Manager/Vault and CI.
4. **Data Archive & Purge:** Export required compliance records and purge remaining PII/data according to the `retention` schedule.
5. **DNS & Monitoring:** Remove obsolete `DNS` records, TLS certificates, synthetic probes, alerts, and `monitors` to prevent orphan paging.
6. **Repository & ADR:** Mark the repository read-only (`archive` state) and record a final `ADR` documenting decommission date and data disposition.
