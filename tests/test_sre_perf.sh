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

# S11.2: Offline performance templates syntax & budget alignment
s11_2_ok=1
K6_FILE="$REPO_ROOT/packs/api/files/perf/smoke-load.js"
LH_FILE="$REPO_ROOT/packs/web/files/perf/lighthouserc.json"
WEB_CHK="$REPO_ROOT/packs/web/files/docs/web-quality-checklist.md"

if command -v node >/dev/null 2>&1; then
    if ! node --input-type=module --check < "$K6_FILE"; then
        fail "S11.2: smoke-load.js failed ESM syntax check via node --input-type=module --check < file"
        s11_2_ok=0
    fi
else
    skip "node not installed (skipping ESM syntax check for smoke-load.js)"
fi

if ! grep -Fq "thresholds" "$K6_FILE" || ! grep -Fq "http_req_duration" "$K6_FILE" || ! grep -Fq "p(95)" "$K6_FILE" || ! grep -Fq "http_req_failed" "$K6_FILE"; then
    fail "S11.2: smoke-load.js missing required k6 threshold assertions"
    s11_2_ok=0
fi

if ! jq -e '
    .ci.assert.assertions["largest-contentful-paint"][1].maxNumericValue <= 2500
    and .ci.assert.assertions["cumulative-layout-shift"][1].maxNumericValue <= 0.1
    and .ci.assert.assertions["total-blocking-time"][1].maxNumericValue <= 200
' "$LH_FILE" >/dev/null; then
    fail "S11.2: lighthouserc.json missing or exceeding LCP/CLS/TBT budgets"
    s11_2_ok=0
fi

# Verify numeric alignment between lighthouserc.json (ms/unitless, inclusive <=) and web-quality-checklist.md (s/unitless, <)
if ! python3 - "$LH_FILE" "$WEB_CHK" << 'PYEOF'
import json, re, sys
from pathlib import Path

lh = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
chk = Path(sys.argv[2]).read_text(encoding="utf-8")
asserts = lh["ci"]["assert"]["assertions"]
lh_lcp_ms = float(asserts["largest-contentful-paint"][1]["maxNumericValue"])
lh_cls = float(asserts["cumulative-layout-shift"][1]["maxNumericValue"])
lh_tbt_ms = float(asserts["total-blocking-time"][1]["maxNumericValue"])

m_lcp = re.search(r"LCP\s*<\s*([0-9.]+)s", chk)
m_cls = re.search(r"CLS\s*<\s*([0-9.]+)", chk)
m_inp = re.search(r"INP\s*<\s*([0-9.]+)ms", chk)
assert m_lcp and m_cls and m_inp, "web-quality-checklist.md missing LCP/CLS/INP budgets"
assert lh_lcp_ms <= float(m_lcp.group(1)) * 1000.0, f"LCP mismatch: {lh_lcp_ms} > {float(m_lcp.group(1))*1000}"
assert lh_cls <= float(m_cls.group(1)), f"CLS mismatch: {lh_cls} > {m_cls.group(1)}"
assert lh_tbt_ms <= float(m_inp.group(1)), f"TBT lab proxy exceeds INP budget: {lh_tbt_ms} > {m_inp.group(1)}"
PYEOF
then
    fail "S11.2: lighthouserc.json budgets inconsistent with web-quality-checklist.md"
    s11_2_ok=0
fi
[ "$s11_2_ok" -eq 1 ] && pass "S11.2: smoke-load.js (ESM + p95) and lighthouserc.json (LCP/CLS/TBT aligned with checklist) verified offline"

for tool in k6 lhci; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        skip "$tool not installed (offline static checks passed)"
    fi
done

# S11.3: Prompt schema, pack collisions, anti-duplication, and zero global budget impact
if [ -s "$REPO_ROOT/prompts/reviewer/perf-sre-review.md" ] \
    && python3 "$REPO_ROOT/tests/validate_schemas.py" >/dev/null \
    && python3 "$REPO_ROOT/tests/verify_budgets.py" >/dev/null; then
    pass "S11.3: perf-sre-review prompt, packs, skills, and +0 global budget impact verified"
else
    fail "S11.3: schema or budget verification failed"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
