#!/usr/bin/env bash
# Spec 014 verification suite: S14.1–S14.5 (smart bootstrap profiles, trait/monorepo detection,
# safe task runner auto-wiring, on-demand ai-workflow add, and upgrade backward compatibility).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export AI_WORKFLOW_ROOT="$REPO_ROOT"
AI_WF="$REPO_ROOT/bin/ai-workflow"

PASS_COUNT=0
FAIL_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

TMP_BASE="$(mktemp -d)"
trap 'rm -rf "$TMP_BASE"' EXIT
ISO_HOME="$TMP_BASE/iso_home"
mkdir -p "$ISO_HOME"

init_git_repo() {
    local dir="$1"
    local remote_url="${2:-https://github.com/example/demo.git}"
    local commits="${3:-6}"
    mkdir -p "$dir"
    git -C "$dir" init -q
    git -C "$dir" config user.email "test@example.com"
    git -C "$dir" config user.name "Test"
    git -C "$dir" remote add origin "$remote_url"
    for n in $(seq 1 "$commits"); do
        printf 'c%d\n' "$n" >> "$dir/.history"
        git -C "$dir" add .history
        git -C "$dir" commit -q -m "chore: commit $n"
    done
}

# --- S14.1(a): React Native / Expo in-progress repo -> minimal profile, <= 10 files, NO web/lighthouse/docker/biome ---
RN_REPO="$TMP_BASE/finance_app"
init_git_repo "$RN_REPO" "https://github.com/example/finance-app.git" 8
printf 'module.exports = {};\n' > "$RN_REPO/babel.config.js"
printf '{"rules":{}}\n' > "$RN_REPO/.eslintrc.json"
cat > "$RN_REPO/package.json" << 'EOF'
{
  "name": "finance-app",
  "dependencies": {
    "react": "18.3.1",
    "react-native": "0.76.0",
    "expo": "~52.0.0"
  },
  "devDependencies": {
    "eslint": "^9.0.0"
  }
}
EOF

rn_dry="$(HOME="$ISO_HOME" "$AI_WF" init "$RN_REPO" --dry-run </dev/null 2>&1)"
rn_create_count="$(printf '%s\n' "$rn_dry" | grep -c '\[CREATE\]' || true)"
if printf '%s' "$rn_dry" | grep -Fq "Profile: minimal" \
    && printf '%s' "$rn_dry" | grep -Fq "Selected packs: [core,lang-ts,mobile]" \
    && [ "$rn_create_count" -le 10 ] \
    && ! printf '%s' "$rn_dry" | grep -Fq "lighthouserc.json" \
    && ! printf '%s' "$rn_dry" | grep -Fq "ts.Dockerfile" \
    && ! printf '%s' "$rn_dry" | grep -Fq "biome.json" \
    && ! printf '%s' "$rn_dry" | grep -Fq ".gitlab-ci.yml" \
    && ! printf '%s' "$rn_dry" | grep -Fq "Makefile"; then
    pass "S14.1(a): RN/Expo in-progress defaults to minimal ($rn_create_count files), packs=[core,lang-ts,mobile], zero web/docker/biome/Makefile"
else
    fail "S14.1(a): RN/Expo dry-run failed (count=$rn_create_count, out=$rn_dry)"
fi

# --- S14.1(b): Serverless TS API in-progress repo -> minimal profile, detects [core,lang-ts,api,data] + serverless trait ---
API_REPO="$TMP_BASE/finance_api"
init_git_repo "$API_REPO" "https://github.com/example/finance-api.git" 8
mkdir -p "$API_REPO/src"
printf 'export default {};\n' > "$API_REPO/src/index.ts"
printf 'name = "finance-api"\n' > "$API_REPO/wrangler.toml"
cat > "$API_REPO/package.json" << 'EOF'
{
  "name": "finance-api",
  "dependencies": {
    "hono": "^4.0.0",
    "drizzle-orm": "^0.36.0"
  }
}
EOF

api_json="$(python3 -B "$REPO_ROOT/bin/lib/detect_packs.py" "$API_REPO" --ci-provider auto --json)"
api_dry="$(HOME="$ISO_HOME" "$AI_WF" init "$API_REPO" --dry-run </dev/null 2>&1)"
api_create_count="$(printf '%s\n' "$api_dry" | grep -c '\[CREATE\]' || true)"
if printf '%s' "$api_json" | grep -Fq '"serverless"' \
    && printf '%s' "$api_dry" | grep -Fq "Selected packs: [core,lang-ts,api,data]" \
    && printf '%s' "$api_dry" | grep -Fq "Profile: minimal" \
    && [ "$api_create_count" -le 10 ] \
    && ! printf '%s' "$api_dry" | grep -Fq "ts.Dockerfile"; then
    pass "S14.1(b): Serverless TS API detects [core,lang-ts,api,data] + serverless trait, minimal ($api_create_count files)"
else
    fail "S14.1(b): Serverless TS API failed (count=$api_create_count, json=$api_json, out=$api_dry)"
fi

# --- S14.2(a): Monorepo + Infra + AI-App detection (ignoring symlinks) ---
MONO="$TMP_BASE/monorepo"
mkdir -p "$MONO/apps/web" "$MONO/services/api" "$MONO/infra" "$TMP_BASE/outside_pkg"
printf '{"dependencies":{"next":"15.0.0"}}\n' > "$MONO/apps/web/package.json"
printf '[project]\ndependencies = ["fastapi", "openai"]\n' > "$MONO/services/api/pyproject.toml"
printf 'terraform {}\n' > "$MONO/infra/main.tf"
printf '{"dependencies":{"react-native":"0.76.0"}}\n' > "$TMP_BASE/outside_pkg/package.json"
ln -s "$TMP_BASE/outside_pkg" "$MONO/packages"

mono_ok="$(python3 -B "$REPO_ROOT/bin/lib/detect_packs.py" "$MONO" --json | python3 -B -c '
import json, sys
d = json.load(sys.stdin)
assert d["packs"] == ["core", "lang-python", "lang-ts", "ai-app", "api", "infra", "web"], d["packs"]
assert "monorepo" in d["traits"], d["traits"]
assert "mobile" not in d["packs"], "symlinked packages/ must be ignored"
print("OK")
' 2>/dev/null || echo "FAIL")"
if [ "$mono_ok" = "OK" ]; then
    pass "S14.2(a): Monorepo detects [core,lang-python,lang-ts,ai-app,api,infra,web] + monorepo trait while ignoring symlinks"
else
    fail "S14.2(a): Monorepo detection failed"
fi

# --- S14.2(b): Conflict-aware standard profile (ESLint skips biome.json, GitHub CI only, docker included for express) ---
EXP_REPO="$TMP_BASE/express_svc"
init_git_repo "$EXP_REPO" "https://github.com/example/express-svc.git" 2
printf '{"rules":{}}\n' > "$EXP_REPO/.eslintrc.json"
printf '{"name":"svc","dependencies":{"express":"^4.19.0"}}\n' > "$EXP_REPO/package.json"

exp_dry="$(HOME="$ISO_HOME" "$AI_WF" init "$EXP_REPO" --profile standard --dry-run </dev/null 2>&1)"
if printf '%s' "$exp_dry" | grep -Fq "[SKIP-CONFLICT] biome.json" \
    && printf '%s' "$exp_dry" | grep -Fq ".github/workflows/ci.yml" \
    && ! printf '%s' "$exp_dry" | grep -Fq ".gitlab-ci.yml" \
    && printf '%s' "$exp_dry" | grep -Eq '\[CREATE\][[:space:]]+justfile$' \
    && ! printf '%s' "$exp_dry" | grep -Eq '\[CREATE\][[:space:]]+Makefile$' \
    && printf '%s' "$exp_dry" | grep -Fq "docker/ts.Dockerfile"; then
    pass "S14.2(b): Standard profile skips biome.json on ESLint conflict, emits single GitHub CI + justfile + docker"
else
    fail "S14.2(b): Standard profile conflict/CI check failed (out=$exp_dry)"
fi

# --- S14.3: Safe auto-wiring of justfile and Makefile (with shell-injection guard) ---
WIRE_REPO="$TMP_BASE/wire_repo"
mkdir -p "$WIRE_REPO"
printf 'lockfileVersion: 9.0\n' > "$WIRE_REPO/pnpm-lock.yaml"
cat > "$WIRE_REPO/package.json" << 'EOF'
{
  "name": "wire-demo",
  "scripts": {
    "lint": "eslint .",
    "test": "vitest run",
    "build": "tsc",
    "evil;rm -rf /": "echo pwned"
  }
}
EOF

HOME="$ISO_HOME" "$AI_WF" init "$WIRE_REPO" --profile minimal --task-runner just --yes </dev/null >/dev/null
if [ -f "$WIRE_REPO/justfile" ] \
    && [ ! -e "$WIRE_REPO/Makefile" ] \
    && grep -Fq "pnpm install --frozen-lockfile" "$WIRE_REPO/justfile" \
    && grep -Fq "pnpm run lint" "$WIRE_REPO/justfile" \
    && grep -Fq "pnpm run test" "$WIRE_REPO/justfile" \
    && grep -Fq "pnpm run build" "$WIRE_REPO/justfile" \
    && grep -Fq "TODO: configure 'e2e'" "$WIRE_REPO/justfile" \
    && ! grep -Fq "evil" "$WIRE_REPO/justfile" \
    && ! grep -Fq "pwned" "$WIRE_REPO/justfile"; then
    pass "S14.3(a): justfile auto-wired safely with pnpm scripts and rejected malicious script key"
else
    fail "S14.3(a): justfile auto-wiring failed"
fi

WIRE_MAKE="$TMP_BASE/wire_make"
mkdir -p "$WIRE_MAKE"
cp "$WIRE_REPO/pnpm-lock.yaml" "$WIRE_REPO/package.json" "$WIRE_MAKE/"
HOME="$ISO_HOME" "$AI_WF" init "$WIRE_MAKE" --profile minimal --task-runner make --yes </dev/null >/dev/null
if [ -f "$WIRE_MAKE/Makefile" ] \
    && [ ! -e "$WIRE_MAKE/justfile" ] \
    && grep -Fq "pnpm run test" "$WIRE_MAKE/Makefile" \
    && ! grep -Fq "evil" "$WIRE_MAKE/Makefile"; then
    pass "S14.3(b): Makefile auto-wired safely and justfile omitted for --task-runner make"
else
    fail "S14.3(b): Makefile auto-wiring failed"
fi

# S14.3(c) / I1: Go Makefile fmt escapes $$(gofmt -l .) properly
GO_MAKE="$TMP_BASE/go_make"
mkdir -p "$GO_MAKE"
printf 'module example.com/demo\ngo 1.23\n' > "$GO_MAKE/go.mod"
HOME="$ISO_HOME" "$AI_WF" init "$GO_MAKE" --profile minimal --task-runner make --yes </dev/null >/dev/null
if grep -Fq '$$(gofmt -l .)' "$GO_MAKE/Makefile"; then
    pass "S14.3(c): Go Makefile fmt escapes \$\$(gofmt -l .) cleanly"
else
    fail "S14.3(c): Go Makefile fmt missing escaped \$\$(gofmt -l .)"
fi

# --- S14.4: On-demand ai-workflow add <module> + security boundaries ---
sre_dry="$(HOME="$ISO_HOME" "$AI_WF" add sre "$WIRE_REPO" --dry-run 2>&1)"
if printf '%s' "$sre_dry" | grep -Fq "docs/sre/slo-spec.md" \
    && printf '%s' "$sre_dry" | grep -Fq "docs/health-logging-contract.md" \
    && printf '%s' "$sre_dry" | grep -Fq "perf/smoke-load.js" \
    && [ ! -e "$WIRE_REPO/docs/sre/slo-spec.md" ]; then
    pass "S14.4(a): ai-workflow add sre --dry-run lists all SRE files with zero writes"
else
    fail "S14.4(a): add sre --dry-run failed (out=$sre_dry)"
fi

sre_live="$(HOME="$ISO_HOME" "$AI_WF" add sre "$WIRE_REPO" 2>&1)"
sre_second="$(HOME="$ISO_HOME" "$AI_WF" add sre "$WIRE_REPO" 2>&1)"
if printf '%s' "$sre_live" | grep -Fq "Done: 6 created, 0 overwritten" \
    && [ -f "$WIRE_REPO/docs/sre/slo-spec.md" ] \
    && [ -f "$WIRE_REPO/docs/health-logging-contract.md" ] \
    && [ -f "$WIRE_REPO/perf/smoke-load.js" ] \
    && printf '%s' "$sre_second" | grep -Fq "0 created, 0 overwritten"; then
    pass "S14.4(b): ai-workflow add sre creates exactly 6 SRE files and second run is idempotent"
else
    fail "S14.4(b): add sre live/idempotent check failed (live=$sre_live, second=$sre_second)"
fi

set +e
bad_mod_out="$(HOME="$ISO_HOME" "$AI_WF" add invalid-mod "$WIRE_REPO" 2>&1)"
bad_mod_rc=$?
set -e
if [ "$bad_mod_rc" -eq 2 ] && printf '%s' "$bad_mod_out" | grep -Fq "USAGE_ERROR"; then
    pass "S14.4(c): unknown module exits 2 (USAGE_ERROR)"
else
    fail "S14.4(c): expected rc=2 USAGE_ERROR (got rc=$bad_mod_rc, out=$bad_mod_out)"
fi

SYM_ADD="$TMP_BASE/sym_add"
mkdir -p "$SYM_ADD/.github"
ln -s "$TMP_BASE/outside_wf" "$SYM_ADD/.github/workflows"
set +e
sym_out="$(HOME="$ISO_HOME" "$AI_WF" add ci "$SYM_ADD" --ci-provider github-actions 2>&1)"
sym_rc=$?
set -e
if [ "$sym_rc" -eq 6 ] && printf '%s' "$sym_out" | grep -Fq "BOUNDARY_VIOLATION" && [ ! -e "$TMP_BASE/outside_wf" ]; then
    pass "S14.4(d): ai-workflow add rejects symlink destination with exit 6 (BOUNDARY_VIOLATION)"
else
    fail "S14.4(d): expected rc=6 BOUNDARY_VIOLATION (got rc=$sym_rc, out=$sym_out)"
fi

# --- S14.5: Upgrade backward compatibility (missing profile -> full; explicit minimal stays minimal; explicit full respects single task_runner) ---
MIN_UP="$TMP_BASE/min_upgrade"
mkdir -p "$MIN_UP"
HOME="$ISO_HOME" "$AI_WF" init "$MIN_UP" --mode in-progress --profile minimal --yes </dev/null >/dev/null
up_min_out="$(HOME="$ISO_HOME" "$AI_WF" upgrade "$MIN_UP" --dry-run 2>&1)"
if ! printf '%s' "$up_min_out" | grep -Fq "docs/tutorials/index.md" \
    && ! printf '%s' "$up_min_out" | grep -Fq "release-please-config.json"; then
    pass "S14.5(a): upgrade respects profile: minimal and does not flood repo with full-profile docs"
else
    fail "S14.5(a): upgrade flooded minimal repo (out=$up_min_out)"
fi

LEG_31="$TMP_BASE/legacy_310"
mkdir -p "$LEG_31"
cat > "$LEG_31/.ai-workflow.yml" << 'EOF'
workflow_version: "3.1.0"
entry_mode: greenfield
packs: [core]
task_runner: just
ci_provider: github-actions
EOF
up_31_out="$(HOME="$ISO_HOME" "$AI_WF" upgrade "$LEG_31" --dry-run 2>&1)"
if printf '%s' "$up_31_out" | grep -Fq "docs/tutorials/index.md"; then
    pass "S14.5(b): upgrade treats 3.1.0 manifest without profile as full (lists docs/tutorials/index.md)"
else
    fail "S14.5(b): 3.1.0 manifest without profile did not default to full (out=$up_31_out)"
fi

FULL_JUST="$TMP_BASE/full_just"
mkdir -p "$FULL_JUST"
HOME="$ISO_HOME" "$AI_WF" init "$FULL_JUST" --profile full --task-runner just --yes </dev/null >/dev/null
up_fj_out="$(HOME="$ISO_HOME" "$AI_WF" upgrade "$FULL_JUST" --dry-run 2>&1)"
if ! printf '%s' "$up_fj_out" | grep -Eq '\[CREATE\][[:space:]]+Makefile$'; then
    pass "S14.5(c): upgrade on explicit profile: full + task_runner: just does not add Makefile (I2)"
else
    fail "S14.5(c): upgrade added Makefile on explicit profile: full + task_runner: just (out=$up_fj_out)"
fi

# --- S19.1: Serverless/SQL High-Risk Surfaces, monorepo glob_match & version-agnostic headers ---
s19_1_ok=1
for pat in '**/wrangler.toml' '**/wrangler.json' '**/wrangler.jsonc' '**/serverless.*' \
    '**/vercel.json' '**/sst.config.*' '**/samconfig.toml' '**/db/*.sql' '**/db/schema.*' \
    '**/*schema*.sql' '**/seed.sql'; do
    grep -Fq "$pat" "$REPO_ROOT/templates/AGENTS.md" || s19_1_ok=0
done
grep -Fq "v2.6" "$REPO_ROOT/templates/AGENTS.md" && s19_1_ok=0 || true
for tf in "$REPO_ROOT/templates/CLAUDE.md" "$REPO_ROOT/templates/GEMINI.md" "$REPO_ROOT/templates/GLOSSARY.md" \
    "$REPO_ROOT/rules/GEMINI.md" "$REPO_ROOT/rules/claude-workflow-block.md"; do
    grep -Fq "v2.5" "$tf" && s19_1_ok=0 || true
done
if ! python3 -B - "$REPO_ROOT/hooks/pre-tool-guard.py" << 'PYEOF'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("ptg", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
assert mod.glob_match("wrangler.toml", "**/wrangler.toml")
assert mod.glob_match("apps/api/wrangler.toml", "**/wrangler.toml")
assert mod.glob_match("src/db/schema.sql", "**/db/schema.*")
assert not mod.glob_match("src/db/client.ts", "**/db/*.sql")
PYEOF
then
    s19_1_ok=0
fi
if [ "$s19_1_ok" -eq 1 ]; then
    pass "S19.1: serverless/SQL High-Risk globs match root+monorepo paths and version-agnostic headers verified"
else
    fail "S19.1: High-Risk globs, glob_match, or header check failed"
fi

# --- S19.2: Raw SQL/D1 data pack detection, symlink rejection & Wrangler dry-run build wiring ---
# Fixture A: migrations-only + wrangler.toml + no build script
CF_A="$TMP_BASE/cf_mig_only"
init_git_repo "$CF_A" "https://github.com/example/cf-a.git" 8
mkdir -p "$CF_A/migrations"
printf 'CREATE TABLE items (id INTEGER PRIMARY KEY);\n' > "$CF_A/migrations/0001_init.sql"
printf 'name = "cf-a"\n' > "$CF_A/wrangler.toml"
printf '{"name":"cf-a","dependencies":{"hono":"^4.0.0"}}\n' > "$CF_A/package.json"
cfa_json="$(python3 -B "$REPO_ROOT/bin/lib/detect_packs.py" "$CF_A" --json)"
cfa_init="$(HOME="$ISO_HOME" "$AI_WF" init "$CF_A" --yes </dev/null 2>&1)"
cfa_cnt="$(printf '%s\n' "$cfa_init" | grep -c '\[CREATE\]' || true)"

# Fixture B: schema-only + wrangler.jsonc + explicit build script
CF_B="$TMP_BASE/cf_schema_only"
init_git_repo "$CF_B" "https://github.com/example/cf-b.git" 8
mkdir -p "$CF_B/src/db"
printf 'CREATE TABLE users (id INTEGER PRIMARY KEY);\n' > "$CF_B/src/db/schema.sql"
printf '{"name":"cf-b"}\n' > "$CF_B/wrangler.jsonc"
printf '{"name":"cf-b","scripts":{"build":"vite build"},"dependencies":{"hono":"^4.0.0"}}\n' > "$CF_B/package.json"
cfb_json="$(python3 -B "$REPO_ROOT/bin/lib/detect_packs.py" "$CF_B" --json)"
HOME="$ISO_HOME" "$AI_WF" init "$CF_B" --yes </dev/null >/dev/null

# Fixtures C1-C3: symlink traps (must NOT detect data)
SYM_EXT="$TMP_BASE/sym_ext"
mkdir -p "$SYM_EXT"
printf 'CREATE TABLE x (id INT);\n' > "$SYM_EXT/0001.sql"
printf 'CREATE TABLE y (id INT);\n' > "$SYM_EXT/schema.sql"

CF_C1="$TMP_BASE/cf_c1"; mkdir -p "$CF_C1"
printf '{"name":"c1","dependencies":{"hono":"^4.0.0"}}\n' > "$CF_C1/package.json"
ln -s "$SYM_EXT" "$CF_C1/migrations"
c1_json="$(python3 -B "$REPO_ROOT/bin/lib/detect_packs.py" "$CF_C1" --json)"

CF_C2="$TMP_BASE/cf_c2"; mkdir -p "$CF_C2/migrations"
printf '{"name":"c2","dependencies":{"hono":"^4.0.0"}}\n' > "$CF_C2/package.json"
ln -s "$SYM_EXT/0001.sql" "$CF_C2/migrations/0001.sql"
c2_json="$(python3 -B "$REPO_ROOT/bin/lib/detect_packs.py" "$CF_C2" --json)"

CF_C3="$TMP_BASE/cf_c3"; mkdir -p "$CF_C3/src"
printf '{"name":"c3","dependencies":{"hono":"^4.0.0"}}\n' > "$CF_C3/package.json"
ln -s "$SYM_EXT" "$CF_C3/src/db"
ln -s "$SYM_EXT/schema.sql" "$CF_C3/schema.sql"
c3_json="$(python3 -B "$REPO_ROOT/bin/lib/detect_packs.py" "$CF_C3" --json)"

# Fixture D (pnpm) & Fixture E (bun): verify non-npm package manager Wrangler build wiring
CF_PNPM="$TMP_BASE/cf_pnpm"
init_git_repo "$CF_PNPM" "https://github.com/example/cf-pnpm.git" 8
printf 'name = "cf-pnpm"\n' > "$CF_PNPM/wrangler.toml"
printf 'lockfileVersion: "9.0"\n' > "$CF_PNPM/pnpm-lock.yaml"
printf '{"name":"cf-pnpm","dependencies":{"hono":"^4.0.0"}}\n' > "$CF_PNPM/package.json"
HOME="$ISO_HOME" "$AI_WF" init "$CF_PNPM" --yes </dev/null >/dev/null

CF_BUN="$TMP_BASE/cf_bun"
init_git_repo "$CF_BUN" "https://github.com/example/cf-bun.git" 8
printf '{"name":"cf-bun"}\n' > "$CF_BUN/wrangler.json"
printf 'lockfile\n' > "$CF_BUN/bun.lock"
printf '{"name":"cf-bun","dependencies":{"hono":"^4.0.0"}}\n' > "$CF_BUN/package.json"
HOME="$ISO_HOME" "$AI_WF" init "$CF_BUN" --yes </dev/null >/dev/null

if printf '%s' "$cfa_json" | grep -Fq '"file:migrations/*.sql"' \
    && printf '%s' "$cfa_json" | grep -Fq '"serverless"' \
    && printf '%s' "$cfa_init" | grep -Fq "Selected packs: [core,lang-ts,api,data]" \
    && [ "$cfa_cnt" -le 10 ] \
    && grep -Fq "npx --no-install wrangler deploy --dry-run --outdir .wrangler/dry-run" "$CF_A/justfile" \
    && grep -Fq "pnpm exec wrangler deploy --dry-run --outdir .wrangler/dry-run" "$CF_PNPM/justfile" \
    && grep -Fq "bun run wrangler deploy --dry-run --outdir .wrangler/dry-run" "$CF_BUN/justfile" \
    && printf '%s' "$cfb_json" | grep -Fq '"file:src/db/schema.sql"' \
    && grep -Fq "npm run build" "$CF_B/justfile" \
    && ! printf '%s' "$c1_json" | grep -Fq '"data"' \
    && ! printf '%s' "$c2_json" | grep -Fq '"data"' \
    && ! printf '%s' "$c3_json" | grep -Fq '"data"'; then
    pass "S19.2: raw SQL/D1 detection (migrations + schema.sql), symlink traps C1-C3 rejected, and Wrangler dry-run build wiring (npm/pnpm/bun) verified"
else
    fail "S19.2: raw SQL/D1 detection or Wrangler wiring failed (cfa_cnt=$cfa_cnt)"
fi

printf '\n=== Summary: %d passed, %d failed ===\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
