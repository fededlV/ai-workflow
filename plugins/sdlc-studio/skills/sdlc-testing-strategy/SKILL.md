---
name: sdlc-testing-strategy
description: Enforce non-tautological test quality with test-diff coverage, diff-scoped mutation testing, property-based and contract tests, synthetic test data, and expiring flaky-test quarantine.
---

# SDLC Testing Strategy

Apply this skill when designing test suites, verifying `test-diff`, or auditing AI-generated tests for tautologies.

## 1. Test Pyramid & Quality Gates (OQ-8 Accepted)

- **Unit & Characterization:** Fast, offline, deterministic; lock legacy behaviors before refactoring.
- **Diff Line Coverage (`test-diff`):** Minimum `>= 80%` on changed lines.
- **Diff-Scoped Mutation Score (`test-diff`):** Minimum `>= 70%` on changed lines (advisory in `v2.7`, blocking in `v3.0`). Target changed lines only to avoid full-repo timeouts:
  - TypeScript: `Stryker` | Python: `mutmut` | Go: `gremlins` | Java: `PIT`.
- **Property-Based Testing:** Use `Hypothesis` (Python) or `fast-check` (TS) for parsers, serializers, and state machines.
- **API Contract Testing:** Use `Pact` or `Schemathesis` at service boundaries.

## 2. Test Data & Flaky-Test Quarantine

- **Synthetic Data Only:** Build fixtures and factories; never commit or seed production PII.
- **Quarantine Policy:** Annotate flaky tests with `@quarantine(ticket, expires_on)` (`<= 14` days max); expired quarantines fail CI until fixed or deleted.
- **Offline CI Determinism:** Unit/schema suites must never require live paid LLM API keys or unverified optional binaries.
