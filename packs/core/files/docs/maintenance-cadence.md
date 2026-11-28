# Maintenance Cadence & Feature Deprecation Policy

## Maintenance Cadence
- **Weekly:** Review automated dependency PRs (`Renovate` / lockfile updates) and address `High`/`Critical` advisories promptly.
- **Monthly:** Triage technical debt, flaky-test quarantine expirations, and open `.security-exceptions.yml` waivers.
- **Quarterly:** Re-run read-only Onboarding Health Audit (`reviewer/health-audit`), backup-restore drill, and SLI/SLO error-budget review.

## Feature Deprecation Policy
1. Announce deprecation with a replacement path, migration guide, and minimum sunset window (`Deprecation` / `Sunset` headers for APIs).
2. Track remaining usage metrics until traffic reaches zero or the sunset date passes.
3. Remove feature code and configuration cleanly in a dedicated release, updating `CHANGELOG.md` and docs.
