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

# S7.2(a): Auto-detection & composed bootstrap on Python(FastAPI) + TS(React) repo
ISO_HOME="$TMP_BASE/iso_home"
mkdir -p "$ISO_HOME"
PY_TS_REPO="$TMP_BASE/py_ts_repo"
mkdir -p "$PY_TS_REPO"
printf '[project]\nname = "demo"\ndependencies = ["fastapi"]\n' > "$PY_TS_REPO/pyproject.toml"
printf '{"name":"web","dependencies":{"react":"^18.0.0"}}\n' > "$PY_TS_REPO/package.json"

before_snap="$(cd "$PY_TS_REPO" && find . -maxdepth 4 | sort)"
dry_out="$(HOME="$ISO_HOME" "$REPO_ROOT/bin/project-bootstrap" "$PY_TS_REPO" --dry-run </dev/null 2>&1)"
after_snap="$(cd "$PY_TS_REPO" && find . -maxdepth 4 | sort)"
if [ "$before_snap" = "$after_snap" ] && printf '%s' "$dry_out" | grep -Fq "Selected packs: [core,lang-python,lang-ts,api,web]"; then
    pass "S7.2(a): --dry-run proposes exact ordered packs [core,lang-python,lang-ts,api,web] with 0 writes"
else
    fail "S7.2(a): --dry-run pack detection failed (snap_eq=$([ "$before_snap" = "$after_snap" ] && echo yes || echo no), out=$dry_out)"
fi

# S7.2(b): Apply writes .ai-workflow.yml (3.0.0), pack exports, and portable COPIED pack skills (0 symlinks)
HOME="$ISO_HOME" "$REPO_ROOT/bin/project-bootstrap" "$PY_TS_REPO" --yes </dev/null >/dev/null
manifest_ok="$(python3 -c "
import yaml
d = yaml.safe_load(open('$PY_TS_REPO/.ai-workflow.yml'))
assert d['workflow_version'] == '3.0.0'
assert d['task_runner'] == 'just'
assert d['ci_provider'] == 'both'
assert d['packs'] == ['core', 'lang-python', 'lang-ts', 'api', 'web']
print('OK')
" 2>/dev/null || echo "FAIL")"
if [ "$manifest_ok" = "OK" ] \
    && [ -f "$PY_TS_REPO/docs/api-contract-checklist.md" ] \
    && [ -f "$PY_TS_REPO/docs/web-quality-checklist.md" ] \
    && [ -f "$PY_TS_REPO/.agents/skills/pack-api-contracts/SKILL.md" ] \
    && [ ! -L "$PY_TS_REPO/.agents/skills/pack-api-contracts/SKILL.md" ] \
    && [ -f "$PY_TS_REPO/.claude/skills/pack-api-contracts/SKILL.md" ] \
    && [ ! -L "$PY_TS_REPO/.claude/skills/pack-api-contracts/SKILL.md" ]; then
    pass "S7.2(b): bootstrap writes .ai-workflow.yml (3.0.0), pack files, and regular copied pack skills"
else
    fail "S7.2(b): composed bootstrap verification failed (manifest=$manifest_ok)"
fi

# S7.2(c): Unknown --packs bogus exits 3 (PACK_NOT_FOUND)
set +e
bad_p_out="$(HOME="$ISO_HOME" "$REPO_ROOT/bin/project-bootstrap" "$PY_TS_REPO" --packs bogus --dry-run </dev/null 2>&1)"
bad_p_rc=$?
set -e
if [ "$bad_p_rc" -eq 3 ] && printf '%s' "$bad_p_out" | grep -Fq "PACK_NOT_FOUND"; then
    pass "S7.2(c): unknown --packs bogus exits 3 (PACK_NOT_FOUND)"
else
    fail "S7.2(c): expected rc=3 PACK_NOT_FOUND (got rc=$bad_p_rc, out=$bad_p_out)"
fi

printf '\n=== Summary: %d passed, %d failed ===\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
