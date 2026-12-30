#!/usr/bin/env bash
# Spec 032 S32.1: the specialist policy, its validation, and the selection of specialists for a diff.
set -euo pipefail
export AI_WORKFLOW_TELEMETRY=off AI_WORKFLOW_ENGRAM=off PYTHONDONTWRITEBYTECODE=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS_COUNT=0
FAIL_COUNT=0
pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME"
git config --global user.email t@example.com
git config --global user.name T
git config --global init.defaultBranch main

# The script reads the policy of its own checkout, so the tests run a copy with a policy that they can change.
TOOL="$TMP/tool"
POLICY="$TOOL/policies/review-specialists.json"
mkdir -p "$TOOL/bin/lib" "$TOOL/policies"
cp "$REPO_ROOT/bin/lib/specialists.py" "$TOOL/bin/lib/" || fail "bin/lib/specialists.py is missing"
real_policy() { cp "$REPO_ROOT/policies/review-specialists.json" "$POLICY"; }
real_policy || fail "policies/review-specialists.json is missing"

R="$TMP/repo"
git init -q "$R"
cd "$R"
mkdir -p specs/demo hooks
printf 'x\n' | tee hooks/old.sh hooks/mode.sh hooks/edit.sh app.txt > /dev/null
printf 'a\0b' > hooks/data.bin
touch specs/demo/tasks.md specs/demo/handoff.md
git add -A && git commit -qm init
printf -- '- **Baseline Commit:** `%s`\n' "$(git rev-parse HEAD)" > specs/demo/spec.md
git add -A && git commit -qm spec

PATCH="$TMP/audit.patch"
make_patch() { # write the diff of the present tree, exactly as `ai-workflow review audit` builds it, and reset the tree
    python3 -B - "$REPO_ROOT/bin/lib" > "$PATCH" << 'PY'
import sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
import review_runner as rr
sys.stdout.buffer.write(rr.build_diff(rr.Spec.load(rr.Repo.find(Path.cwd()), "demo")))
PY
    git reset -q --hard
    git clean -fdxq
}
add_files() { local f; for f in "$@"; do mkdir -p "$(dirname "./$f")"; printf 'new\n' > "./$f"; done; }
select_for() { RC=0; OUT="$(python3 -I -B "$TOOL/bin/lib/specialists.py" select --patch "$PATCH" "$@" 2>"$TMP/err")" || RC=$?; }
check() { # check <label> <jq filter on the output> [args...] : exit 0, one line, empty stderr
    local label="$1" filter="$2"; shift 2
    select_for "$@"
    if [ "$RC" -eq 0 ] && [ ! -s "$TMP/err" ] && [ "$(wc -l <<< "$OUT")" -eq 1 ] && jq -e "$filter" > /dev/null <<< "$OUT"; then
        pass "$label"
    else
        fail "$label (rc=$RC out='$OUT' err='$(cat "$TMP/err")')"
    fi
}
refused() { # refused <label> [args...] : exit 2, one stderr line, empty stdout
    local label="$1"; shift
    select_for "$@"
    if [ "$RC" -eq 2 ] && [ -z "$OUT" ] && [ "$(wc -l < "$TMP/err")" -eq 1 ]; then
        pass "$label"
    else
        fail "$label (rc=$RC out='$OUT' err='$(cat "$TMP/err")')"
    fi
}

# --- S32.1a: every pattern, one specialist at a time ---
matches() { # matches <id> <matching paths> <other paths> : the paths are separated by spaces
    local id="$1" yes no
    read -ra yes <<< "$2"; read -ra no <<< "$3"
    add_files "${yes[@]}" "${no[@]}"
    make_patch
    jq --arg id "$id" '.specialists |= map(select(.id == $id))' "$REPO_ROOT/policies/review-specialists.json" > "$POLICY"
    check "S32.1a: $id selects exactly its paths" \
        "(.selected | length) == 1 and .selected[0].id == \"$id\" and .skipped == []
         and (.selected[0].paths | sort) == ($(printf '%s\n' "${yes[@]}" | jq -R . | jq -cs .) | sort)"
    add_files "${no[@]}"
    make_patch
    check "S32.1a: $id ignores other paths" '. == {"selected": [], "skipped": []}'
}
matches security \
    "src/Auth/token.py web/Login.tsx a/permissions.py lib/secret_scan.py x/credentials.ts crypto.go b/route-guard.ts hooks/a/b.sh policies/p.json" \
    "src/author.py sub/hooks/a.sh sub/policies/p.json docs/a.md specs/auth/login.sql"
matches data \
    "db/migrations/1/up.txt a/b.SQL prisma/schema.prisma docs/db-migration-plan.md docs/backup-restore-drill.md docs/data-privacy-matrix.md" \
    "migrations.txt sub/docs/db-migration-plan.md a.sqlite specs/x/a.sql"
matches iac \
    "main.tf a/b.tfvars a/b.tofu deploy/k8s/a.yml charts/helm/v.yaml infra/a.txt sub/infra/b.txt" \
    "a.tf.md infrastructure/a.txt specs/a.tf"
matches devops \
    "Dockerfile a/api.dockerfile .dockerignore docker-compose.yml a/compose.prod.yaml .github/workflows/ci.yml sub/.github/workflows/c.yml .gitlab-ci.yml .devcontainer/a.json sub/.devcontainer/b.json" \
    ".github/CODEOWNERS compose.json specs/Dockerfile"
matches perf \
    "perf/a.js sub/perf/b.js docs/sre/slo.md lighthouserc.json tests/k6-smoke.js" \
    "performance/a.js docs/sre.md specs/perf/a.js"

real_policy
if jq -e '(keys == ["schema_version", "specialists"]) and .schema_version == 1
    and [.specialists[] | "\(.id)=\(.prompt)"] == ["security=reviewer/security-audit", "data=reviewer/data-migration-review",
        "iac=reviewer/cloud-iac-audit", "devops=reviewer/devops-container-review", "perf=reviewer/perf-sre-review"]
    and [.specialists[].paths | length] == [9, 6, 7, 9, 5]' "$POLICY" > /dev/null; then
    pass "S32.1a: the policy has the specified IDs, prompts and number of patterns"
else
    fail "S32.1a: the policy differs from the spec"
fi

# --- S32.1a: limit and order ---
add_files app.md; make_patch
check "S32.1a: no match selects nothing" '. == {"selected": [], "skipped": []}'
check "S32.1a: a named specialist needs no match" \
    '. == {"selected": [{"id": "perf", "prompt": "reviewer/perf-sre-review", "paths": null}], "skipped": []}' --also perf
add_files perf/a.js Dockerfile main.tf a.sql; make_patch
IDS='[[.selected[].id], .skipped]'
check "S32.1a: two matches fit, in policy order" "$IDS == [[\"data\",\"iac\"],[\"devops\",\"perf\"]]"
check "S32.1a: a named ID comes first" "$IDS == [[\"security\",\"data\"],[\"iac\",\"devops\",\"perf\"]]" --also security
check "S32.1a: named IDs keep their order" "$IDS == [[\"perf\",\"security\"],[\"data\",\"iac\",\"devops\"]]" --also perf,security
check "S32.1a: an ID named and matched is selected once, as named" \
    "$IDS == [[\"devops\",\"data\"],[\"iac\",\"perf\"]] and .selected[0].paths == null and .selected[1].paths == [\"a.sql\"]" --also devops
check "S32.1c: spaces after the comma are allowed" "$IDS[0] == [\"perf\",\"iac\"]" --also "perf, iac"

# --- S32.1b: every kind of file ---
printf 'y\n' >> hooks/edit.sh
rm hooks/old.sh
chmod +x hooks/mode.sh
printf 'c\0d' > hooks/data.bin
: > hooks/empty.sh
ln -s a hooks/link
add_files 'hooks/two words b/x' $'hooks/tab\there' $'hooks/line\nbreak' 'hooks/"quoted"\n' 'hooks/ñandú' $'hooks/\x01\x7f'
# Content that looks like a header must not add a path.
printf 'diff --git a/hooks/fake b/hooks/fake\n--- a/hooks/fake\n' > notes.txt
make_patch
check "S32.1b: deleted, binary, mode-only, empty and quoted files are listed" '
    (.selected[0].paths | sort) == (["hooks/edit.sh", "hooks/old.sh", "hooks/mode.sh", "hooks/data.bin", "hooks/empty.sh",
        "hooks/link", "hooks/two words b/x", "hooks/tab\there", "hooks/line\nbreak", "hooks/\"quoted\"\\n", "hooks/ñandú",
        "hooks/\u0001\u007f"] | sort)'
rm hooks/edit.sh; ln -s app.txt hooks/edit.sh; make_patch
check "S32.1b: a file that becomes a link is listed once" '.selected[0].paths == ["hooks/edit.sh"]'
add_files $'hooks/\xff'; make_patch
select_for
if [ "$RC" -eq 0 ] && python3 -c 'import json, sys
sys.exit([p.encode("utf-8", "surrogateescape") for p in json.loads(sys.argv[1])["selected"][0]["paths"]] != [b"hooks/\xff"])' "$OUT"; then
    pass "S32.1b: a name that is not UTF-8 survives the JSON"
else
    fail "S32.1b: a name that is not UTF-8 (rc=$RC out='$OUT')"
fi

# --- S32.2a: the part of the diff for a specialist ---
cut_out() { RC=0; python3 -I -B "$TOOL/bin/lib/specialists.py" extract --patch "$PATCH" <<< "$1" > "$TMP/part" 2>"$TMP/err" || RC=$?; }
add_files a.txt $'hooks/b\xff' hooks/c.sh z.txt; rm app.txt; make_patch
select_for
# Python, because jq replaces the bytes that are not UTF-8.
cut_out "$(python3 -c 'import json, sys; print(json.dumps(json.loads(sys.argv[1])["selected"][0]["paths"]))' "$OUT")"
if [ "$RC" -eq 0 ] && [ "$(grep -ac '^diff --git' "$TMP/part")" -eq 2 ] && python3 -c 'import sys
part, whole = (open(name, "rb").read() for name in sys.argv[1:])
sys.exit(not part.startswith(b"diff --git ") or part + b"diff --git a/specs/demo/spec.md" not in whole)' "$TMP/part" "$PATCH"; then
    pass "S32.2a: extract prints the complete sections of the paths, byte by byte"
else
    fail "S32.2a: extract (rc=$RC err='$(cat "$TMP/err")')"
fi
for input in '["nope"]' '["z.txt","nope"]' '[]' '{}' '[1]' 'x'; do
    cut_out "$input"
    if [ "$RC" -eq 2 ] && [ ! -s "$TMP/part" ] && [ "$(wc -l < "$TMP/err")" -eq 1 ]; then
        pass "S32.2a: extract refuses $input"
    else
        fail "S32.2a: extract must refuse $input (rc=$RC err='$(cat "$TMP/err")')"
    fi
done

# --- S32.1c: arguments and diff ---
add_files hooks/a.sh; make_patch
refused "S32.1c: an unknown ID" --also nope
refused "S32.1c: a repeated ID" --also perf,perf
refused "S32.1c: more than two IDs" --also perf,data,iac
refused "S32.1c: an empty list" --also ""
refused "S32.1c: an empty ID" --also perf,
refused "S32.1c: an unknown option" --bogus
cp "$PATCH" "$TMP/good.patch"
bad_patch() { refused "S32.1c: $1"; cp "$TMP/good.patch" "$PATCH"; }
rm "$PATCH"; bad_patch "a missing diff"
: > "$PATCH"; bad_patch "an empty diff"
{ echo garbage; cat "$TMP/good.patch"; } > "$PATCH"; bad_patch "text before the first file"
{ cat "$TMP/good.patch"; echo "Submodule lib 1234567..89abcde:"; } > "$PATCH"; bad_patch "a file without a header"
sed -i '1s| b/| c/|' "$PATCH"; bad_patch "a header without the b/ prefix"
sed -i '1s|b/hooks/a|b/hooks/b|' "$PATCH"; bad_patch "a header with two different names"

# --- S32.1c and S32.1d: policy ---
POL="$TMP/policies"
validate() { RC=0; OUT="$(AI_WORKFLOW_POLICIES_DIR="$POL" python3 -B "$REPO_ROOT/tests/validate_schemas.py" --policies 2>&1)" || RC=$?; }
mkdir "$POL"
cp "$REPO_ROOT"/policies/*.json "$POL/"
validate
if [ "$RC" -eq 0 ]; then pass "S32.1d: the policies of the repository are valid"; else fail "S32.1d: valid policies (out='$OUT')"; fi
rejects() { # rejects <label> <text that names the entry or key>
    validate
    if [ "$RC" -eq 1 ] && grep -F 'FAIL: review-specialists.json: ' <<< "$OUT" | grep -Fq -- "$2"; then
        pass "S32.1d: validate_schemas.py rejects $1"
    else
        fail "S32.1d: validate_schemas.py must reject $1 (rc=$RC out='$OUT')"
    fi
}
bad_policy() { # bad_policy <label> <jq edit> <text that names the entry or key>
    jq "$2" "$REPO_ROOT/policies/review-specialists.json" | tee "$POLICY" > "$POL/review-specialists.json"
    refused "S32.1c: a policy with $1"
    rejects "$1" "$3"
}
bad_policy "a missing root key" 'del(.schema_version)' schema_version
bad_policy "no specialists key" 'del(.specialists)' specialists
bad_policy "an unknown root key" '.extra = 1' extra
bad_policy "a list as root" '[.]' object
bad_policy "another schema_version" '.schema_version = 2' schema_version
bad_policy "a boolean schema_version" '.schema_version = true' schema_version
bad_policy "specialists that are not a list" '.specialists = {}' specialists
bad_policy "an entry that is not an object" '.specialists[1] = "data"' 'specialists[1]'
bad_policy "an entry without paths" 'del(.specialists[1].paths)' paths
bad_policy "an entry with an unknown key" '.specialists[1].extra = 1' extra
bad_policy "a repeated id" '.specialists[1].id = "security"' security
for id in Data 1data data_x general adjudication ""; do
    bad_policy "the id '$id'" ".specialists[1].id = \"$id\"" 'specialists[1].id'
done
bad_policy "an id with a final newline" '.specialists[1].id = "data\n"' 'specialists[1].id'
bad_policy "a numeric id" '.specialists[1].id = 1' 'specialists[1].id'
for prompt in reviewer/../builder/tdd-slice builder/tdd-slice reviewer/ security-audit; do
    bad_policy "the prompt '$prompt'" ".specialists[1].prompt = \"$prompt\"" 'specialists[1].prompt'
done
bad_policy "a prompt that is not text" '.specialists[1].prompt = null' 'specialists[1].prompt'
bad_policy "empty paths" '.specialists[1].paths = []' 'specialists[1].paths'
bad_policy "paths that are text" '.specialists[1].paths = "*.sql"' 'specialists[1].paths'
bad_policy "an empty path" '.specialists[1].paths = ["a", ""]' 'specialists[1].paths'
bad_policy "a path that is not text" '.specialists[1].paths = [1]' 'specialists[1].paths'
echo '{' | tee "$POLICY" > "$POL/review-specialists.json"
refused "S32.1c: a policy that is not JSON"
rejects "a file that is not JSON" JSON
rm "$POLICY" "$POL/review-specialists.json"
refused "S32.1c: a missing policy"
rejects "a missing file" 'cannot be read'

jq '.specialists[1].prompt = "reviewer/no-such-prompt"' "$REPO_ROOT/policies/review-specialists.json" |
    tee "$POLICY" > "$POL/review-specialists.json"
rejects "a prompt without a file" 'specialists[1].prompt'
check "S32.1d: the script does not look for the prompt file" "$IDS == [[\"security\"],[]]"
jq '.specialists = []' "$REPO_ROOT/policies/review-specialists.json" | tee "$POLICY" > "$POL/review-specialists.json"
check "S32.1c: an empty list selects nothing" '. == {"selected": [], "skipped": []}'
validate
if [ "$RC" -eq 0 ]; then pass "S32.1c: an empty list is a valid policy"; else fail "S32.1c: empty list (out='$OUT')"; fi

printf '\n%d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
