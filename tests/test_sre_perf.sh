#!/usr/bin/env bash
# Spec 011 verification suite: pack-scoped SRE, OTel, performance templates, and perf-sre-review prompt.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS_COUNT=0
FAIL_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }
skip() { printf 'SKIP: %s\n' "$1"; }

check_headings() {
    local file="$1"
    shift
    if [ ! -s "$file" ]; then
        fail "Missing or empty template: $file"
        return 1
    fi
    local ok=1
    for h in "$@"; do
        if ! grep -Fq "$h" "$file"; then
            fail "Missing required heading [$h] in $file"
            ok=0
        fi
    done
    [ "$ok" -eq 1 ]
}

# S11.1: SRE & Health/Logging templates + 4 language OTel starters
s11_1_ok=1
check_headings "$REPO_ROOT/packs/api/files/docs/sre/slo-spec.md" "## SLIs & SLOs" "## Error Budget Policy" "## Symptom-Based Alerts" || s11_1_ok=0
check_headings "$REPO_ROOT/packs/api/files/docs/sre/runbook.md" "## Triage & Diagnostics" "## Mitigation & Rollback" || s11_1_ok=0
check_headings "$REPO_ROOT/packs/api/files/docs/sre/postmortem-blameless.md" "## Timeline" "## Contributing Factors" "## Action Items" || s11_1_ok=0
check_headings "$REPO_ROOT/packs/api/files/docs/sre/incident-response.md" "## Severity Matrix (SEV1–SEV4)" "## Roles & Communications" || s11_1_ok=0
check_headings "$REPO_ROOT/packs/api/files/docs/health-logging-contract.md" "## Health Endpoints (/healthz & /readyz)" "## Structured JSON Logging & PII Redaction" || s11_1_ok=0

for pair in "lang-python:otel-python.md" "lang-ts:otel-ts.md" "lang-go:otel-go.md" "lang-java:otel-java.md"; do
    pack="${pair%%:*}"
    fname="${pair#*:}"
    f="$REPO_ROOT/packs/$pack/files/docs/$fname"
    if [ ! -s "$f" ] || ! grep -Fq "OTLP" "$f" || ! grep -Fq "correlation_id" "$f"; then
        fail "S11.1: OTel starter missing or incomplete: $f"
        s11_1_ok=0
    fi
done
[ "$s11_1_ok" -eq 1 ] && pass "S11.1: SRE templates, health/logging contract, and 4 language OTel starters verified"

# Pack schema validation
if python3 "$REPO_ROOT/tests/validate_schemas.py" --packs >/dev/null; then
    pass "S11.1b: packs schema validation passed (0 collisions, 0 duplication)"
else
    fail "S11.1b: packs schema validation failed"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
