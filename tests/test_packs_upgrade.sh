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

# S7.2(b): Apply writes .ai-workflow.yml (current VERSION), pack exports, and portable COPIED pack skills (0 symlinks)
CUR_VER="$(tr -d '[:space:]' < "$REPO_ROOT/VERSION")"
HOME="$ISO_HOME" "$REPO_ROOT/bin/project-bootstrap" "$PY_TS_REPO" --yes </dev/null >/dev/null
manifest_ok="$(python3 -c "
import yaml
d = yaml.safe_load(open('$PY_TS_REPO/.ai-workflow.yml'))
assert d['workflow_version'] == '$CUR_VER'
assert d['task_runner'] == 'just'
assert d['ci_provider'] == 'github-actions'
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
    pass "S7.2(b): bootstrap writes .ai-workflow.yml ($CUR_VER), pack files, and regular copied pack skills"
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

# S7.3(a): Legacy project lacking .ai-workflow.yml with customized AGENTS.md -> upgrade --dry-run (0 writes)
AI_WF="$REPO_ROOT/bin/ai-workflow"
LEG_PROJ="$TMP_BASE/legacy_v25"
mkdir -p "$LEG_PROJ"
printf '# MY CUSTOM AGENTS\n' > "$LEG_PROJ/AGENTS.md"
sha_ag_orig="$(sha256sum "$LEG_PROJ/AGENTS.md" | awk '{print $1}')"
before_up="$(cd "$LEG_PROJ" && find . -maxdepth 4 | sort)"

up_dry_out="$("$AI_WF" upgrade "$LEG_PROJ" --dry-run 2>&1)"
after_up="$(cd "$LEG_PROJ" && find . -maxdepth 4 | sort)"
if [ "$before_up" = "$after_up" ] \
    && printf '%s' "$up_dry_out" | grep -Fq "2.x-legacy -> $CUR_VER" \
    && printf '%s' "$up_dry_out" | grep -Fq "[CREATE]" \
    && printf '%s' "$up_dry_out" | grep -Fq "[MANUAL-MERGE] AGENTS.md"; then
    pass "S7.3(a): upgrade --dry-run reports 2.x-legacy -> $CUR_VER, [CREATE], [MANUAL-MERGE] with 0 writes"
else
    fail "S7.3(a): upgrade --dry-run failed (out=$up_dry_out)"
fi

# S7.3(b): Apply upgrade creates additive files + .ai-workflow.yml and preserves customized AGENTS.md byte-identically
"$AI_WF" upgrade "$LEG_PROJ" >/dev/null
sha_ag_after="$(sha256sum "$LEG_PROJ/AGENTS.md" | awk '{print $1}')"
if [ "$sha_ag_orig" = "$sha_ag_after" ] && [ -f "$LEG_PROJ/.ai-workflow.yml" ] && [ -f "$LEG_PROJ/justfile" ]; then
    pass "S7.3(b): upgrade apply creates additive files + .ai-workflow.yml and preserves custom AGENTS.md"
else
    fail "S7.3(b): upgrade apply failed (sha_eq=$([ "$sha_ag_orig" = "$sha_ag_after" ] && echo yes || echo no))"
fi

# S7.4: Second upgrade run is strictly idempotent (STATUS: OK (0 changes))
up_idem_out="$("$AI_WF" upgrade "$LEG_PROJ" 2>&1)"
if printf '%s' "$up_idem_out" | grep -Fq "STATUS: OK (0 changes)"; then
    pass "S7.4: second upgrade run exits 0 with STATUS: OK (0 changes)"
else
    fail "S7.4: expected STATUS: OK (0 changes), got: $up_idem_out"
fi

# S7.3 negative checks: malformed YAML (4), non-SemVer (4), downgrade (9), symlink escape (6)
BAD_YAML="$TMP_BASE/bad_yaml"
mkdir -p "$BAD_YAML"
printf 'workflow_version: [unterminated\n' > "$BAD_YAML/.ai-workflow.yml"
set +e; out_y="$("$AI_WF" upgrade "$BAD_YAML" --dry-run 2>&1)"; rc_y=$?; set -e

NON_SEM="$TMP_BASE/non_semver"
mkdir -p "$NON_SEM"
printf 'workflow_version: "not-a-version"\n' > "$NON_SEM/.ai-workflow.yml"
set +e; out_ns="$("$AI_WF" upgrade "$NON_SEM" --dry-run 2>&1)"; rc_ns=$?; set -e

FUTURE_VER="$TMP_BASE/future_ver"
mkdir -p "$FUTURE_VER"
printf 'workflow_version: "9.9.9"\npacks: [core]\n' > "$FUTURE_VER/.ai-workflow.yml"
set +e; out_fv="$("$AI_WF" upgrade "$FUTURE_VER" --dry-run 2>&1)"; rc_fv=$?; set -e

SYM_UP="$TMP_BASE/sym_upgrade"
mkdir -p "$SYM_UP"
ln -s "$TMP_BASE/outside_up_target" "$SYM_UP/justfile"
set +e; out_su="$("$AI_WF" upgrade "$SYM_UP" 2>&1)"; rc_su=$?; set -e

if [ "$rc_y" -eq 4 ] && [ "$rc_ns" -eq 4 ] && [ "$rc_fv" -eq 9 ] && [ "$rc_su" -eq 6 ] && [ ! -e "$TMP_BASE/outside_up_target" ]; then
    pass "S7.3(c): negative guards pass (malformed=4, non-SemVer=4, downgrade=9, symlink=6)"
else
    fail "S7.3(c): negative guards failed (yaml=$rc_y, nonsem=$rc_ns, future=$rc_fv, sym=$rc_su)"
fi

# I-1 & I-2 regressions: preserve custom user keys in .ai-workflow.yml & reject invalid manifest fields (exit 4)
PRES_PROJ="$TMP_BASE/preserve_keys"
mkdir -p "$PRES_PROJ"
cat > "$PRES_PROJ/.ai-workflow.yml" << 'EOF'
workflow_version: "2.7.0"
entry_mode: greenfield
packs: [core]
task_runner: just
ci_provider: github-actions
custom_team_owner: platform-team
EOF
"$AI_WF" upgrade "$PRES_PROJ" --packs api >/dev/null
if grep -Fq "custom_team_owner: platform-team" "$PRES_PROJ/.ai-workflow.yml" \
    && grep -Fq "api" "$PRES_PROJ/.ai-workflow.yml" \
    && [ ! -e "$PRES_PROJ/.gitlab-ci.yml" ]; then
    pass "I-1: upgrade preserves extra user keys, merges --packs additively, and honors ci_provider"
else
    fail "I-1: upgrade failed to preserve custom keys or honor ci_provider"
fi

BAD_CI="$TMP_BASE/bad_ci_provider"
mkdir -p "$BAD_CI"
printf 'workflow_version: "3.0.0"\npacks: [core]\nci_provider: github\n' > "$BAD_CI/.ai-workflow.yml"
set +e; "$AI_WF" upgrade "$BAD_CI" --dry-run >/dev/null 2>&1; rc_bci=$?; set -e

BAD_PK="$TMP_BASE/bad_packs_str"
mkdir -p "$BAD_PK"
printf 'workflow_version: "3.0.0"\npacks: "core,api"\n' > "$BAD_PK/.ai-workflow.yml"
set +e; "$AI_WF" upgrade "$BAD_PK" --dry-run >/dev/null 2>&1; rc_bpk=$?; set -e

if [ "$rc_bci" -eq 4 ] && [ "$rc_bpk" -eq 4 ]; then
    pass "I-2: invalid ci_provider and non-list packs exit 4 (MANIFEST_INVALID)"
else
    fail "I-2: expected rc=4 for bad ci_provider ($rc_bci) and non-list packs ($rc_bpk)"
fi

printf '\n=== Summary: %d passed, %d failed ===\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
