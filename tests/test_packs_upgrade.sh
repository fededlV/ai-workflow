#!/usr/bin/env bash
# Spec 007 verification suite: S7.1–S7.4 (pack schema, cycles, collisions, auto-detection,
# composed bootstrap, .ai-workflow.yml, non-destructive upgrade, and idempotency).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export AI_WORKFLOW_ROOT="$REPO_ROOT"

PASS_COUNT=0
FAIL_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

TMP_BASE="$(mktemp -d)"
trap 'rm -rf "$TMP_BASE"' EXIT

# S7.1(a): Positive packs schema validation on repo packs/
if python3 "$REPO_ROOT/tests/validate_schemas.py" --packs >/dev/null 2>&1; then
    pass "S7.1(a): validate_schemas.py --packs passes on repo packs/"
else
    fail "S7.1(a): validate_schemas.py --packs failed on repo packs/"
fi

# S7.1(b): Negative test — missing required key in pack.json must fail (exit 1)
BAD_KEY_DIR="$TMP_BASE/packs_bad_key"
mkdir -p "$BAD_KEY_DIR/core"
printf '{"name":"core","version":"3.0.0"}\n' > "$BAD_KEY_DIR/core/pack.json"
set +e
out_k="$(AI_WORKFLOW_PACKS_DIR="$BAD_KEY_DIR" python3 "$REPO_ROOT/tests/validate_schemas.py" --packs 2>&1)"
rc_k=$?
set -e
if [ "$rc_k" -ne 0 ] && printf '%s' "$out_k" | grep -Fq "missing required keys"; then
    pass "S7.1(b): missing required key in pack.json fails validation"
else
    fail "S7.1(b): expected failure on missing key (rc=$rc_k, out=$out_k)"
fi

# S7.1(c): Negative test — requires cycle (a -> b -> a) must fail (exit 1)
CYC_DIR="$TMP_BASE/packs_cycle"
mkdir -p "$CYC_DIR/core" "$CYC_DIR/a" "$CYC_DIR/b"
cp "$REPO_ROOT/packs/core/pack.json" "$CYC_DIR/core/pack.json"
printf '{"name":"a","version":"3.0.0","kind":"domain","description":"a","requires":["b"],"exports":[],"skills":[],"commands":{}}\n' > "$CYC_DIR/a/pack.json"
printf '{"name":"b","version":"3.0.0","kind":"domain","description":"b","requires":["a"],"exports":[],"skills":[],"commands":{}}\n' > "$CYC_DIR/b/pack.json"
set +e
out_c="$(AI_WORKFLOW_PACKS_DIR="$CYC_DIR" python3 "$REPO_ROOT/tests/validate_schemas.py" --packs 2>&1)"
rc_c=$?
set -e
if [ "$rc_c" -ne 0 ] && printf '%s' "$out_c" | grep -Fq "cycle"; then
    pass "S7.1(c): requires cycle fails validation"
else
    fail "S7.1(c): expected cycle failure (rc=$rc_c, out=$out_c)"
fi

# S7.1(d): Negative test — two packs exporting same file path must fail (exit 1)
COL_DIR="$TMP_BASE/packs_collision"
mkdir -p "$COL_DIR/core" "$COL_DIR/p1/files" "$COL_DIR/p2/files"
cp "$REPO_ROOT/packs/core/pack.json" "$COL_DIR/core/pack.json"
printf 'x\n' > "$COL_DIR/p1/files/dup.txt"
printf 'y\n' > "$COL_DIR/p2/files/dup.txt"
printf '{"name":"p1","version":"3.0.0","kind":"lang","description":"p1","requires":["core"],"exports":["dup.txt"],"skills":[],"commands":{}}\n' > "$COL_DIR/p1/pack.json"
printf '{"name":"p2","version":"3.0.0","kind":"lang","description":"p2","requires":["core"],"exports":["dup.txt"],"skills":[],"commands":{}}\n' > "$COL_DIR/p2/pack.json"
set +e
out_col="$(AI_WORKFLOW_PACKS_DIR="$COL_DIR" python3 "$REPO_ROOT/tests/validate_schemas.py" --packs 2>&1)"
rc_col=$?
set -e
if [ "$rc_col" -ne 0 ] && printf '%s' "$out_col" | grep -Fq "collides with pack"; then
    pass "S7.1(d): exported file-path collision across packs fails validation"
else
    fail "S7.1(d): expected collision failure (rc=$rc_col, out=$out_col)"
fi

# S7.1(e): Negative test — pack colliding with base templates/AGENTS.md must fail (exit 1)
TPL_COL="$TMP_BASE/packs_tpl_col"
mkdir -p "$TPL_COL/core/files"
printf '# dup\n' > "$TPL_COL/core/files/AGENTS.md"
printf '{"name":"core","version":"3.0.0","kind":"core","description":"c","requires":[],"exports":["AGENTS.md"],"skills":[],"commands":{}}\n' > "$TPL_COL/core/pack.json"
set +e
out_tc="$(AI_WORKFLOW_PACKS_DIR="$TPL_COL" python3 "$REPO_ROOT/tests/validate_schemas.py" --packs 2>&1)"
rc_tc=$?
set -e
if [ "$rc_tc" -ne 0 ] && printf '%s' "$out_tc" | grep -Fq "collides with base templates/"; then
    pass "S7.1(e): pack export colliding with base templates/ fails validation"
else
    fail "S7.1(e): expected base templates collision failure (rc=$rc_tc, out=$out_tc)"
fi

printf '\n=== Summary: %d passed, %d failed ===\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
