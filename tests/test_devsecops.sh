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

# S6.3: Stage 1 scan runner (--no-docker local SKIP vs --ci fail-closed, no fake digests, SARIF gate wiring)
EMPTY_BIN="$TMP_DIR/empty_bin"
mkdir -p "$EMPTY_BIN"
cat > "$EMPTY_BIN/docker" << 'EOF'
#!/usr/bin/env bash
echo "DOCKER_MUST_NOT_BE_CALLED" >&2
exit 99
EOF
chmod +x "$EMPTY_BIN/docker"
set +e
loc_out="$(PATH="$EMPTY_BIN:/usr/bin:/bin" bash "$SCANNER" --stage 1 --no-docker --target "$TMP_DIR" 2>&1)"
loc_rc=$?
ci_out="$(PATH="$EMPTY_BIN:/usr/bin:/bin" bash "$SCANNER" --stage 1 --no-docker --ci --target "$TMP_DIR" 2>&1)"
ci_rc=$?
# Missing flag value exits 2
bash "$SCANNER" --stage >/dev/null 2>&1; rc_missing_val=$?
# --use-docker without real digest fails closed with DOCKER_DIGEST_REQUIRED (exit 2)
dock_out="$(PATH="$EMPTY_BIN:/usr/bin:/bin" GITLEAKS_IMAGE="ghcr.io/gitleaks/gitleaks@sha256:0000000000000000000000000000000000000000000000000000000000000001" bash "$SCANNER" --stage 1 --use-docker --target "$TMP_DIR" 2>&1)"
dock_rc=$?
set -e

# Stubbed scanners: semgrep emits warning (Medium) with exit 1 -> must NOT abort osv-scanner and must exit 0 (OQ-8)
STUB_BIN="$TMP_DIR/stub_bin"
mkdir -p "$STUB_BIN"
cat > "$STUB_BIN/gitleaks" << 'EOF'
#!/usr/bin/env bash
out=""; while [ $# -gt 0 ]; do [ "$1" = "--report-path" ] && out="$2"; shift; done
printf '{"version":"2.1.0","runs":[{"tool":{"driver":{"name":"gitleaks"}},"results":[]}]}' > "$out"
EOF
cat > "$STUB_BIN/semgrep" << 'EOF'
#!/usr/bin/env bash
out=""; while [ $# -gt 0 ]; do [ "$1" = "--output" ] && out="$2"; shift; done
printf '{"version":"2.1.0","runs":[{"tool":{"driver":{"name":"semgrep"}},"results":[{"ruleId":"py.warn","level":"warning"}]}]}' > "$out"
exit 1
EOF
cat > "$STUB_BIN/osv-scanner" << 'EOF'
#!/usr/bin/env bash
out=""; while [ $# -gt 0 ]; do [ "$1" = "--output" ] && out="$2"; shift; done
printf '{"version":"2.1.0","runs":[{"tool":{"driver":{"name":"osv-scanner"}},"results":[]}]}' > "$out"
EOF
chmod +x "$STUB_BIN/gitleaks" "$STUB_BIN/semgrep" "$STUB_BIN/osv-scanner"
stub_out="$(PATH="$STUB_BIN:/usr/bin:/bin" bash "$SCANNER" --stage 1 --no-docker --target "$TMP_DIR" 2>&1)"
stub_rc=$?

# D4: Scanner crash (non-zero exit with NO SARIF output) must fail closed in --ci mode (SCANNER_FAILED)
CRASH_BIN="$TMP_DIR/crash_bin"
mkdir -p "$CRASH_BIN"
cp "$STUB_BIN/gitleaks" "$STUB_BIN/osv-scanner" "$CRASH_BIN/"
printf '#!/usr/bin/env bash\nexit 2\n' > "$CRASH_BIN/semgrep"
chmod +x "$CRASH_BIN/semgrep"
set +e
crash_out="$(PATH="$CRASH_BIN:/usr/bin:/bin" bash "$SCANNER" --stage 1 --no-docker --ci --target "$TMP_DIR" 2>&1)"
crash_rc=$?
set -e

if [ "$loc_rc" -eq 0 ] && printf '%s\n' "$loc_out" | grep -Fq "SKIP (gitleaks)" \
    && ! printf '%s\n' "$loc_out" | grep -Fq "DOCKER_MUST_NOT_BE_CALLED" \
    && [ "$ci_rc" -eq 1 ] && printf '%s\n' "$ci_out" | grep -Fq "TOOL_MISSING" \
    && [ "$rc_missing_val" -eq 2 ] && [ "$dock_rc" -eq 2 ] \
    && printf '%s\n' "$dock_out" | grep -Fq "DOCKER_DIGEST_REQUIRED" \
    && ! grep -Fq "0000000000000000" "$SCANNER" \
    && [ "$stub_rc" -eq 0 ] && printf '%s\n' "$stub_out" | grep -Fq "ran=3 skipped=0 sarif=3" \
    && [ "$crash_rc" -eq 1 ] && printf '%s\n' "$crash_out" | grep -Fq "SCANNER_FAILED"; then
    pass "S6.3: Stage 1 scan skips with --no-docker (never invokes docker), fails closed in --ci (missing or crashed), rejects fake digests, and wires all 3 tools to SARIF gate"
else
    fail "S6.3: scan runner check failed (loc=$loc_rc ci=$ci_rc miss=$rc_missing_val dock=$dock_rc stub=$stub_rc crash=$crash_rc)"
fi

# S6.4: Opt-in templates validation (Renovate must NOT set requiredStatusChecks: null)
if jq -e '.packageRules[] | select(.matchUpdateTypes==["patch"] and .automerge==true and (has("requiredStatusChecks") | not))' "$REPO_ROOT/templates-optional/renovate.json" >/dev/null \
    && jq -e '.block_severities == ["Critical", "High"]' "$REPO_ROOT/templates-optional/security-policy.json" >/dev/null; then
    pass "S6.4: opt-in renovate.json (patch-only automerge waiting for status checks) and security-policy.json (Critical+High) valid"
else
    fail "S6.4: opt-in template JSON validation failed"
fi

# S6.5: SARIF Critical+High severity gate (including rule defaultConfiguration.level, case-insensitive JSON, and SEVERITY_BLOCK on expired waivers)
cat > "$TMP_DIR/sarif_high.json" << 'EOF'
{"version":"2.1.0","runs":[{"tool":{"driver":{"name":"semgrep","rules":[{"id":"py.sql","properties":{"security-severity":"8.0"}}]}},"results":[{"ruleId":"py.sql","level":"error"}]}]}
EOF
cat > "$TMP_DIR/sarif_rule_level.json" << 'EOF'
{"version":"2.1.0","runs":[{"tool":{"driver":{"name":"codeql","rules":[{"id":"py.sqli","defaultConfiguration":{"level":"error"}}]}},"results":[{"ruleId":"py.sqli"}]}]}
EOF
cat > "$TMP_DIR/sarif_crit.json" << 'EOF'
{"version":"2.1.0","runs":[{"tool":{"driver":{"name":"semgrep","rules":[{"id":"py.rce","properties":{"security-severity":"9.8"}}]}},"results":[{"ruleId":"py.rce","level":"error"}]}]}
EOF
cat > "$TMP_DIR/sarif_med.json" << 'EOF'
{"version":"2.1.0","runs":[{"tool":{"driver":{"name":"semgrep"}},"results":[{"ruleId":"py.warn","level":"warning"},{"ruleId":"py.note","level":"note"}]}]}
EOF
cat > "$TMP_DIR/norm_upper.json" << 'EOF'
{"findings":[{"tool":"semgrep","rule":"py.sql","severity":"HIGH"}]}
EOF

s65_ok=1
python3 -B "$SEV_GATE" --today 2026-11-27 "$TMP_DIR/sarif_high.json" >/dev/null 2>&1 && s65_ok=0 || true
python3 -B "$SEV_GATE" --today 2026-11-27 "$TMP_DIR/sarif_rule_level.json" >/dev/null 2>&1 && s65_ok=0 || true
python3 -B "$SEV_GATE" --today 2026-11-27 "$TMP_DIR/sarif_crit.json" >/dev/null 2>&1 && s65_ok=0 || true
python3 -B "$SEV_GATE" --today 2026-11-27 "$TMP_DIR/norm_upper.json" >/dev/null 2>&1 && s65_ok=0 || true
python3 -B "$SEV_GATE" --today 2026-11-27 "$TMP_DIR/sarif_med.json" >/dev/null || s65_ok=0
python3 -B "$SEV_GATE" --today 2026-11-27 --exceptions "$TMP_DIR/exc_valid.json" "$TMP_DIR/sarif_high.json" >/dev/null || s65_ok=0
set +e
exp_out="$(python3 -B "$SEV_GATE" --today 2026-11-27 --exceptions "$TMP_DIR/exc_today.json" "$TMP_DIR/sarif_high.json" 2>&1)"
exp_rc=$?
set -e
if [ "$exp_rc" -ne 1 ] || ! printf '%s\n' "$exp_out" | grep -Fq "SEVERITY_BLOCK"; then
    s65_ok=0
fi
[ "$s65_ok" -eq 1 ] && pass "S6.5: SARIF severity gate blocks Critical+High (incl. rule defaultConfiguration.level & case-insensitive JSON), passes Medium/Low, and emits SEVERITY_BLOCK on expired waivers" || fail "S6.5: severity gate failed"

# S6.6: Deterministic offline anti-slopsquatting check (including short-name false-positive guard for 'vue')
set +e
python3 -B "$TYPO" --ecosystem pypi reqeusts >/dev/null 2>&1; rc_typo=$?
python3 -B "$TYPO" --ecosystem pypi requests >/dev/null 2>&1; rc_real=$?
python3 -B "$TYPO" --ecosystem npm vue >/dev/null 2>&1; rc_vue=$?
set -e
if [ "$rc_typo" -eq 1 ] && [ "$rc_real" -eq 0 ] && [ "$rc_vue" -eq 0 ]; then
    pass "S6.6: anti-slopsquatting flags 'reqeusts' (exit 1) and passes 'requests' and short npm name 'vue' (exit 0)"
else
    fail "S6.6: anti-slopsquatting failed (typo=$rc_typo real=$rc_real vue=$rc_vue)"
fi

# S6.9: Offline CycloneDX SBOM validator (valid + 3 negative fixtures asserting exit 1 + SBOM_INVALID)
SBOM_VAL="$REPO_ROOT/scripts/validate_sbom.py"
cat > "$TMP_DIR/sbom_ok.json" << 'EOF'
{"bomFormat":"CycloneDX","specVersion":"1.5","components":[{"type":"library","name":"requests","version":"2.32.3"}]}
EOF
cat > "$TMP_DIR/sbom_bad_fmt.json" << 'EOF'
{"bomFormat":"SPDX","specVersion":"2.3","components":[{"name":"a","version":"1.0"}]}
EOF
cat > "$TMP_DIR/sbom_empty_comp.json" << 'EOF'
{"bomFormat":"CycloneDX","specVersion":"1.5","components":[]}
EOF
printf '{bad json\n' > "$TMP_DIR/sbom_malformed.json"

s69_ok=1
python3 -B "$SBOM_VAL" "$TMP_DIR/sbom_ok.json" >/dev/null || s69_ok=0
for bad_f in sbom_bad_fmt.json sbom_empty_comp.json sbom_malformed.json; do
    set +e
    bo="$(python3 -B "$SBOM_VAL" "$TMP_DIR/$bad_f" 2>&1)"
    brc=$?
    set -e
    if [ "$brc" -ne 1 ] || ! printf '%s' "$bo" | grep -Fq "SBOM_INVALID"; then
        s69_ok=0
    fi
done
[ "$s69_ok" -eq 1 ] && pass "S6.9: CycloneDX SBOM validator passes valid fixture and emits SBOM_INVALID (exit 1) on invalid fixtures" || fail "S6.9: SBOM validator failed"

# S6.7: Stage 2 & Stage 3 offline runner (SKIP locally, TOOL_MISSING in --ci, USAGE_ERROR on --stage 4)
set +e
st2_loc="$(PATH="$EMPTY_BIN:/usr/bin:/bin" bash "$SCANNER" --stage 2 --no-docker --target "$TMP_DIR" 2>&1)"; rc_st2_loc=$?
st2_ci="$(PATH="$EMPTY_BIN:/usr/bin:/bin" bash "$SCANNER" --stage 2 --no-docker --ci --target "$TMP_DIR" 2>&1)"; rc_st2_ci=$?
st3_loc="$(PATH="$EMPTY_BIN:/usr/bin:/bin" bash "$SCANNER" --stage 3 --no-docker --target "$TMP_DIR" 2>&1)"; rc_st3_loc=$?
st3_ci="$(PATH="$EMPTY_BIN:/usr/bin:/bin" bash "$SCANNER" --stage 3 --no-docker --ci --target "$TMP_DIR" 2>&1)"; rc_st3_ci=$?
st4_out="$(PATH="$EMPTY_BIN:/usr/bin:/bin" bash "$SCANNER" --stage 4 --no-docker 2>&1)"; rc_st4=$?
set -e
if [ "$rc_st2_loc" -eq 0 ] && printf '%s' "$st2_loc" | grep -Fq "SKIP (trivy)" && printf '%s' "$st2_loc" | grep -Fq "SKIP (syft)" \
    && [ "$rc_st2_ci" -eq 1 ] && printf '%s' "$st2_ci" | grep -Fq "TOOL_MISSING" \
    && [ "$rc_st3_loc" -eq 0 ] && printf '%s' "$st3_loc" | grep -Fq "SKIP (cosign)" \
    && [ "$rc_st3_ci" -eq 1 ] && printf '%s' "$st3_ci" | grep -Fq "TOOL_MISSING" \
    && [ "$rc_st4" -eq 2 ] && printf '%s' "$st4_out" | grep -Fq "USAGE_ERROR"; then
    pass "S6.7: Stage 2/3 runner skips locally, fails closed with TOOL_MISSING in --ci, rejects --stage 4"
else
    fail "S6.7: Stage 2/3 runner failed (st2=$rc_st2_loc/$rc_st2_ci st3=$rc_st3_loc/$rc_st3_ci st4=$rc_st4)"
fi

# S6.8: Trivy SARIF CRITICAL fixture blocks with exit 1 + SEVERITY_BLOCK
cat > "$TMP_DIR/trivy_crit.sarif" << 'EOF'
{"version":"2.1.0","runs":[{"tool":{"driver":{"name":"Trivy","rules":[{"id":"CVE-2026-0001","properties":{"security-severity":"9.8","tags":["vulnerability","security","CRITICAL"]}}]}},"results":[{"ruleId":"CVE-2026-0001","level":"error"}]}]}
EOF
set +e
trivy_out="$(python3 -B "$SEV_GATE" --today 2026-11-27 "$TMP_DIR/trivy_crit.sarif" 2>&1)"
trivy_rc=$?
set -e
if [ "$trivy_rc" -eq 1 ] && printf '%s' "$trivy_out" | grep -Fq "SEVERITY_BLOCK"; then
    pass "S6.8: Trivy SARIF CRITICAL fixture blocked by severity gate (exit 1 SEVERITY_BLOCK)"
else
    fail "S6.8: Trivy SARIF gate failed (rc=$trivy_rc, out=$trivy_out)"
fi

# S6.11: Stage 3 digest-only --image guard (MUTABLE_REF) & preview-only --preview-url guard (INVALID_PREVIEW_URL)
GOOD_DIGEST="ghcr.io/org/app@sha256:191083cdf6c7bda8c76158983163ead5d5cf7b77cf3033e805bb0f5296f51b4b"
set +e
mut_out="$(PATH="$EMPTY_BIN:/usr/bin:/bin" bash "$SCANNER" --stage 3 --no-docker --image "ghcr.io/org/app:latest" 2>&1)"; rc_mut=$?
prod_out="$(PATH="$EMPTY_BIN:/usr/bin:/bin" bash "$SCANNER" --stage 3 --no-docker --preview-url "https://prod.example.com" 2>&1)"; rc_prod=$?
good3_out="$(PATH="$EMPTY_BIN:/usr/bin:/bin" bash "$SCANNER" --stage 3 --no-docker --image "$GOOD_DIGEST" --preview-url "https://pr-42.preview.example.com" 2>&1)"; rc_good3=$?
set -e
if [ "$rc_mut" -eq 2 ] && printf '%s' "$mut_out" | grep -Fq "MUTABLE_REF" \
    && [ "$rc_prod" -eq 2 ] && printf '%s' "$prod_out" | grep -Fq "INVALID_PREVIEW_URL" \
    && [ "$rc_good3" -eq 0 ]; then
    pass "S6.11: Stage 3 rejects mutable tag (MUTABLE_REF) and non-preview URL (INVALID_PREVIEW_URL), accepts digest + preview"
else
    fail "S6.11: Stage 3 guards failed (mut=$rc_mut prod=$rc_prod good3=$rc_good3)"
fi

# B1 regression: trivy exiting 0 without writing SARIF must fail closed in --ci with SCANNER_FAILED
SILENT_BIN="$TMP_DIR/silent_trivy_bin"
mkdir -p "$SILENT_BIN"
printf '#!/usr/bin/env bash\nexit 0\n' > "$SILENT_BIN/trivy"
printf '#!/usr/bin/env bash\nexit 0\n' > "$SILENT_BIN/syft"
chmod +x "$SILENT_BIN/trivy" "$SILENT_BIN/syft"
set +e
sil_out="$(PATH="$SILENT_BIN:/usr/bin:/bin" bash "$SCANNER" --stage 2 --no-docker --ci --target "$TMP_DIR" 2>&1)"
sil_rc=$?
set -e
if [ "$sil_rc" -eq 1 ] && printf '%s' "$sil_out" | grep -Fq "SCANNER_FAILED"; then
    pass "B1: Stage 2 scanner exiting 0 without output fails closed in --ci (exit 1 SCANNER_FAILED)"
else
    fail "B1: expected exit 1 SCANNER_FAILED on silent trivy/syft (got rc=$sil_rc, out=$sil_out)"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
