#!/usr/bin/env bash
# Spec 006 verification suite: Stage 1 scan runner, JSON exceptions, SARIF severity gate, typosquat, prompt & templates.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCANNER="$REPO_ROOT/scripts/run-devsecops-scan.sh"
EXC_VAL="$REPO_ROOT/scripts/validate_security_exceptions.py"
SEV_GATE="$REPO_ROOT/scripts/check_severity_gate.py"
TYPO="$REPO_ROOT/scripts/check_dep_typosquat.py"

PASS_COUNT=0
FAIL_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# S6.1: JSON expiring security exceptions edge cases
cat > "$TMP_DIR/exc_valid.json" << 'EOF'
{"exceptions":[{"id":"EXC-1","tool":"semgrep","rule":"py.sql","justification":"mitigated","owner":"fede","expires_on":"2027-01-01"}]}
EOF
cat > "$TMP_DIR/exc_today.json" << 'EOF'
{"exceptions":[{"id":"EXC-2","tool":"semgrep","rule":"py.sql","justification":"x","owner":"fede","expires_on":"2026-11-27"}]}
EOF
cat > "$TMP_DIR/exc_expired.json" << 'EOF'
{"exceptions":[{"id":"EXC-3","tool":"semgrep","rule":"py.sql","justification":"x","owner":"fede","expires_on":"2026-01-01"}]}
EOF
cat > "$TMP_DIR/exc_missing.json" << 'EOF'
{"exceptions":[{"id":"EXC-4","tool":"semgrep","rule":"py.sql","expires_on":"2027-01-01"}]}
EOF
cat > "$TMP_DIR/exc_baddate.json" << 'EOF'
{"exceptions":[{"id":"EXC-5","tool":"semgrep","rule":"py.sql","justification":"x","owner":"fede","expires_on":"2026-99-99"}]}
EOF
cat > "$TMP_DIR/exc_dup.json" << 'EOF'
{"exceptions":[
  {"id":"EXC-6","tool":"semgrep","rule":"r1","justification":"x","owner":"fede","expires_on":"2027-01-01"},
  {"id":"EXC-6","tool":"semgrep","rule":"r2","justification":"y","owner":"fede","expires_on":"2027-01-01"}
]}
EOF
: > "$TMP_DIR/exc_empty.json"

s61_ok=1
python3 -B "$EXC_VAL" --today 2026-11-27 "$TMP_DIR/exc_valid.json" >/dev/null || s61_ok=0
for bad in exc_today.json exc_expired.json exc_missing.json exc_baddate.json exc_dup.json exc_empty.json; do
    if python3 -B "$EXC_VAL" --today 2026-11-27 "$TMP_DIR/$bad" >/dev/null 2>&1; then
        fail "S6.1: expected failure for $bad"
        s61_ok=0
    fi
done
[ "$s61_ok" -eq 1 ] && pass "S6.1: JSON expiring exceptions validator handles valid + all 6 invalid/expired edge cases"

# S6.2: Prompt resolution & schema validation
if "$REPO_ROOT/bin/ai-workflow" prompts resolve reviewer/devsecops-audit >/dev/null \
    && python3 -B "$REPO_ROOT/tests/validate_schemas.py" >/dev/null; then
    pass "S6.2: reviewer/devsecops-audit resolves cleanly and passes schema + anti-duplication checks"
else
    fail "S6.2: devsecops-audit prompt or schema validation failed"
fi

# S6.3: Stage 1 scan runner (--no-docker local SKIP vs --ci fail-closed + digest pinning)
EMPTY_BIN="$TMP_DIR/empty_bin"
mkdir -p "$EMPTY_BIN"
set +e
loc_out="$(PATH="$EMPTY_BIN:/usr/bin:/bin" bash "$SCANNER" --stage 1 --no-docker --target "$TMP_DIR" 2>&1)"
loc_rc=$?
ci_out="$(PATH="$EMPTY_BIN:/usr/bin:/bin" bash "$SCANNER" --stage 1 --no-docker --ci --target "$TMP_DIR" 2>&1)"
ci_rc=$?
set -e
if [ "$loc_rc" -eq 0 ] && printf '%s\n' "$loc_out" | grep -Fq "SKIP (gitleaks)" \
    && [ "$ci_rc" -eq 1 ] && printf '%s\n' "$ci_out" | grep -Fq "TOOL_MISSING" \
    && grep -Fq "@sha256:" "$SCANNER"; then
    pass "S6.3: Stage 1 scan skips gracefully with --no-docker, fails closed with --ci, and pins Docker images by digest"
else
    fail "S6.3: scan runner check failed (loc_rc=$loc_rc ci_rc=$ci_rc)"
fi

# S6.4: Opt-in templates validation
if jq -e '.packageRules[] | select(.matchUpdateTypes==["patch"] and .automerge==true)' "$REPO_ROOT/templates-optional/renovate.json" >/dev/null \
    && jq -e '.block_severities == ["Critical", "High"]' "$REPO_ROOT/templates-optional/security-policy.json" >/dev/null; then
    pass "S6.4: opt-in renovate.json (patch-only automerge) and security-policy.json (Critical+High) valid"
else
    fail "S6.4: opt-in template JSON validation failed"
fi

# S6.5: SARIF Critical+High severity gate with --exceptions and --today
cat > "$TMP_DIR/sarif_high.json" << 'EOF'
{"version":"2.1.0","runs":[{"tool":{"driver":{"name":"semgrep","rules":[{"id":"py.sql","properties":{"security-severity":"8.0"}}]}},"results":[{"ruleId":"py.sql","level":"error"}]}]}
EOF
cat > "$TMP_DIR/sarif_crit.json" << 'EOF'
{"version":"2.1.0","runs":[{"tool":{"driver":{"name":"semgrep","rules":[{"id":"py.rce","properties":{"security-severity":"9.8"}}]}},"results":[{"ruleId":"py.rce","level":"error"}]}]}
EOF
cat > "$TMP_DIR/sarif_med.json" << 'EOF'
{"version":"2.1.0","runs":[{"tool":{"driver":{"name":"semgrep"}},"results":[{"ruleId":"py.warn","level":"warning"},{"ruleId":"py.note","level":"note"}]}]}
EOF

s65_ok=1
python3 -B "$SEV_GATE" --today 2026-11-27 "$TMP_DIR/sarif_high.json" >/dev/null 2>&1 && s65_ok=0 || true
python3 -B "$SEV_GATE" --today 2026-11-27 "$TMP_DIR/sarif_crit.json" >/dev/null 2>&1 && s65_ok=0 || true
python3 -B "$SEV_GATE" --today 2026-11-27 "$TMP_DIR/sarif_med.json" >/dev/null || s65_ok=0
python3 -B "$SEV_GATE" --today 2026-11-27 --exceptions "$TMP_DIR/exc_valid.json" "$TMP_DIR/sarif_high.json" >/dev/null || s65_ok=0
python3 -B "$SEV_GATE" --today 2026-11-27 --exceptions "$TMP_DIR/exc_today.json" "$TMP_DIR/sarif_high.json" >/dev/null 2>&1 && s65_ok=0 || true
[ "$s65_ok" -eq 1 ] && pass "S6.5: SARIF severity gate blocks Critical+High, passes Medium/Low, and honors non-expired waivers only" || fail "S6.5: severity gate failed"

# S6.6: Deterministic offline anti-slopsquatting check
set +e
python3 -B "$TYPO" --ecosystem pypi reqeusts >/dev/null 2>&1; rc_typo=$?
python3 -B "$TYPO" --ecosystem pypi requests >/dev/null 2>&1; rc_real=$?
set -e
if [ "$rc_typo" -eq 1 ] && [ "$rc_real" -eq 0 ]; then
    pass "S6.6: anti-slopsquatting flags 'reqeusts' (exit 1) and passes 'requests' (exit 0)"
else
    fail "S6.6: anti-slopsquatting failed (typo=$rc_typo real=$rc_real)"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
