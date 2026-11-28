# Zero-Downtime Database Migration Plan (Expand-and-Contract)

> All schema changes are **Tier 3** and must preserve backward compatibility with the currently deployed application version during rollout.

## Expand
1. Add new nullable columns, tables, or indexes (`CREATE INDEX CONCURRENTLY` where supported) without dropping or renaming existing columns.
2. Deploy dual-write application code (writes both old and new schema, reads from old).

## Migrate
1. Backfill historical rows in bounded, idempotent batches with throttling to avoid lock contention or replication lag.
2. Verify row counts and checksum parity between old and new structures; switch application reads to the new schema.

## Contract
1. Only after the previous application version is fully drained and zero reads/writes target the legacy columns, remove dual-write code.
2. Drop deprecated columns/tables in a separate, subsequent migration release.

## Rollback
- During **Expand** and **Migrate**, rollback is a code-only redeploy (schema remains additive and backward-compatible).
- Never combine destructive `DROP`/`ALTER TYPE` with application code deploys in the same release.
