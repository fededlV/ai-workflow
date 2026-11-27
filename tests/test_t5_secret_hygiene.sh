#!/usr/bin/env bash
# T5 Secret Hygiene verification suite (Spec 002 / D-03 / S2.4).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCANNER="$REPO_ROOT/bin/lib/secret_scan.py"

PASS_COUNT=0
FAIL_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

# 1. Clean scan on tracked repo files
if python3 -B "$SCANNER" --git-repo "$REPO_ROOT" >/dev/null 2>&1; then
    pass "S2.4a: tracked ai-workflow repo contains zero un-allowlisted secret patterns"
else
    fail "S2.4a: secret pattern detected in tracked ai-workflow repo"
fi

# 2. Synthetic injected secret fails AND value is strictly redacted
TMP_REPO="$(mktemp -d)"
trap 'rm -rf "$TMP_REPO"' EXIT
git -C "$TMP_REPO" init -q
FAKE_VAL="figd_TEST_SYNTHETIC_987654321" # secret-scan: allow-fixture
printf '{"FIGMA_API_KEY": "%s"}\n' "$FAKE_VAL" > "$TMP_REPO/leaked.json"
git -C "$TMP_REPO" add leaked.json

set +e
out="$(python3 -B "$SCANNER" --git-repo "$TMP_REPO" 2>&1)"
rc=$?
set -e
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Fq "leaked.json" && ! printf '%s\n' "$out" | grep -Fq "$FAKE_VAL"; then
    pass "S2.4b: synthetic secret triggers exit 1 and redacts literal value completely"
else
    fail "S2.4b: synthetic secret detection or redaction failed (rc=$rc)"
fi

# 3. Allowlist marker and tests/fixtures/ are respected
printf '{"FIGMA_API_KEY": "%s"} # secret-scan: allow-fixture\n' "$FAKE_VAL" > "$TMP_REPO/leaked.json"
mkdir -p "$TMP_REPO/tests/fixtures"
printf '{"FIGMA_API_KEY": "%s"}\n' "$FAKE_VAL" > "$TMP_REPO/tests/fixtures/sample.json"
git -C "$TMP_REPO" add leaked.json tests/fixtures/sample.json
if python3 -B "$SCANNER" --git-repo "$TMP_REPO" >/dev/null 2>&1; then
    pass "S2.4c: allow-fixture marker and tests/fixtures/ path are allowlisted"
else
    fail "S2.4c: allowlisted fixtures were falsely flagged"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
