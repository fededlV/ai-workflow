# Periodic Backup & Restore Drill

## Backup & Restore Drill
1. Provision an isolated, non-production restore target (never overwrite production).
2. Restore the latest automated snapshot + WAL/point-in-time logs into the isolated target.
3. Run schema integrity checks, row-count spot checks, and read-only smoke queries against the restored instance.
4. Destroy the temporary restore instance and record results (date, operator, duration, findings).

## RPO/RTO Verification
- **Measured RPO:** Confirm timestamp delta between latest committed transaction and restored point-in-time is `<= target RPO`.
- **Measured RTO:** Confirm end-to-end restore + verification duration is `<= target RTO`.
- Schedule drills at least quarterly and immediately after any major database engine upgrade.
