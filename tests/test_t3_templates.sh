#!/usr/bin/env bash
# T3 verification suite: S3.1 (Project Bootstrap Templates v2.5).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AI_WF="$REPO_ROOT/bin/ai-workflow"

PASS_COUNT=0
FAIL_COUNT=0

pass() {
    printf 'PASS: %s\n' "$1"
    PASS_COUNT=$((PASS_COUNT + 1))
}

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    FAIL_COUNT=$((FAIL_COUNT + 1))
}

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

"$AI_WF" init "$TMP_DIR" >/dev/null
(cd "$TMP_DIR" && "$AI_WF" new-spec sample-feature >/dev/null)

# 1. AGENTS.md contains ## Commands and ## High-Risk Surfaces
if grep -Fq "## Commands" "$TMP_DIR/AGENTS.md" && grep -Fq "## High-Risk Surfaces" "$TMP_DIR/AGENTS.md"; then
    pass "S3.1.1: AGENTS.md contains ## Commands and ## High-Risk Surfaces"
else
    fail "S3.1.1: AGENTS.md missing ## Commands or ## High-Risk Surfaces"
fi

# 2. GLOSSARY.md (with v2.5 terms), CLAUDE.md, GEMINI.md, docs/adr/0000-template.md exist and non-empty
all_present=1
for f in GLOSSARY.md CLAUDE.md GEMINI.md docs/adr/0000-template.md specs/sample-feature/spec.md specs/sample-feature/tasks.md specs/sample-feature/handoff.md; do
    if [ ! -s "$TMP_DIR/$f" ]; then
        fail "S3.1.2: missing or empty $f"
        all_present=0
    fi
done
if [ "$all_present" -eq 1 ]; then
    pass "S3.1.2a: all scaffolded template files exist and are non-empty"
fi

glossary_ok=1
for term in "Tier 1" "Tier 2" "Tier 3" "High-Risk Surfaces" "adversarial-verifier" "ai-delegate"; do
    if ! grep -Fq "$term" "$TMP_DIR/GLOSSARY.md"; then
        fail "S3.1.2b: GLOSSARY.md missing v2.5 term '$term'"
        glossary_ok=0
    fi
done
if [ "$glossary_ok" -eq 1 ]; then
    pass "S3.1.2b: GLOSSARY.md contains v2.5 ubiquitous domain terms"
fi

# 3. handoff.md contains ## Delegation Sessions and ## Prompt Versions
if grep -Fq "Delegation Sessions" "$TMP_DIR/specs/sample-feature/handoff.md" \
    && grep -Fq "Prompt Versions" "$TMP_DIR/specs/sample-feature/handoff.md"; then
    pass "S3.1.3: handoff.md contains Delegation Sessions and Prompt Versions sections"
else
    fail "S3.1.3: handoff.md missing Delegation Sessions or Prompt Versions"
fi

# 4. Neither GEMINI.md nor CLAUDE.md contains legacy "Docs Only" or "NO Implementation Code"
if ! grep -Eq "Docs Only|NO Implementation Code" "$TMP_DIR/GEMINI.md" \
    && ! grep -Eq "Docs Only|NO Implementation Code" "$TMP_DIR/CLAUDE.md"; then
    pass "S3.1.4: neither GEMINI.md nor CLAUDE.md contains legacy Docs Only / NO Implementation Code"
else
    fail "S3.1.4: legacy v1 restriction strings found in GEMINI.md or CLAUDE.md"
fi

# 5. Spec 001 S1.1 + Spec 014: 10-verb Command Contract in AGENTS.md, justfile (--task-runner just), Makefile (--task-runner make) + failing stub + no templates-optional leak
TMP_MAKE_DIR="$(mktemp -d)"
"$REPO_ROOT/bin/project-bootstrap" "$TMP_MAKE_DIR" --task-runner make --yes >/dev/null
verbs_ok=1
for verb in setup lint fmt test test-diff build scan e2e release doctor; do
    for f in AGENTS.md justfile; do
        if [ ! -f "$TMP_DIR/$f" ] || ! grep -Eq "(^|[^a-zA-Z0-9_-])$verb([^a-zA-Z0-9_-]|$)" "$TMP_DIR/$f"; then
            fail "S1.1: missing verb '$verb' in $f"
            verbs_ok=0
        fi
    done
    if [ ! -f "$TMP_MAKE_DIR/Makefile" ] || ! grep -Eq "(^|[^a-zA-Z0-9_-])$verb([^a-zA-Z0-9_-]|$)" "$TMP_MAKE_DIR/Makefile"; then
        fail "S1.1: missing verb '$verb' in Makefile"
        verbs_ok=0
    fi
done
if [ -f "$TMP_DIR/justfile" ] && grep -Eq '^[a-zA-Z0-9_-]+:[a-zA-Z0-9_-]+:' "$TMP_DIR/justfile"; then
    fail "S1.1: justfile contains invalid colon recipe name"
    verbs_ok=0
fi
if [ -f "$TMP_MAKE_DIR/Makefile" ]; then
    set +e
    mk_out="$(make -C "$TMP_MAKE_DIR" doctor 2>&1)"
    mk_rc=$?
    set -e
    if [ "$mk_rc" -eq 0 ] || ! printf '%s\n' "$mk_out" | grep -Fq "TODO:"; then
        fail "S1.1: make doctor should fail with TODO message (got rc=$mk_rc)"
        verbs_ok=0
    fi
fi
rm -rf "$TMP_MAKE_DIR"
if [ -d "$TMP_DIR/templates-optional" ] || [ -d "$TMP_DIR/specs/_variants" ]; then
    fail "S1.1: templates-optional leaked into bootstrapped project"
    verbs_ok=0
fi
if grep -Fq '```globs' "$TMP_DIR/AGENTS.md" && [ "$verbs_ok" -eq 1 ]; then
    pass "S1.1: 10-verb Command Contract, fenced globs, failing make stub, and zero opt-in leak"
elif [ "$verbs_ok" -eq 1 ]; then
    fail "S1.1: AGENTS.md missing fenced globs block"
fi

# 6. Spec 001 S1.2: Mandatory NFR 7-axis section & Surfaces header
nfr_ok=1
for marker in "Surfaces:" "Non-Functional Requirements" "Performance" "Security" "Accessibility" "Privacy/PII" "Availability" "Cost" "Compatibility"; do
    if ! grep -Fq "$marker" "$TMP_DIR/specs/sample-feature/spec.md"; then
        fail "S1.2: spec.md missing '$marker'"
        nfr_ok=0
    fi
done
if [ "$nfr_ok" -eq 1 ]; then
    pass "S1.2: default spec.md contains Surfaces header and all 7 NFR axes"
fi

# 7. Spec 001 S1.3: Brownfield spec variants (--type) + fallback + unified exit code 2
var_ok=1
today="$(date +%Y-%m-%d)"
for pair in "refactor:refactor.md" "audit:audit.md" "migration:migration.md" "incident:incident-hotfix.md" "deprecation:deprecation.md"; do
    vtype="${pair%%:*}"
    vfile="${pair##*:}"
    slug="var-$vtype"
    if ! (cd "$TMP_DIR" && "$AI_WF" new-spec "$slug" --type "$vtype" >/dev/null 2>&1); then
        fail "S1.3: new-spec --type $vtype failed"
        var_ok=0
        continue
    fi
    expected="$TMP_DIR/.expected-$vtype.md"
    sed -e "s/<change-slug>/$slug/g" -e "s/<change>/$slug/g" -e "s/<date>/$today/g" -e "s/<baseline-commit>/none/g" \
        "$REPO_ROOT/templates-optional/spec-variants/$vfile" > "$expected" 2>/dev/null || true
    if [ ! -f "$expected" ] || ! cmp -s "$expected" "$TMP_DIR/specs/$slug/spec.md"; then
        fail "S1.3: generated spec for --type $vtype does not byte-match $vfile"
        var_ok=0
    fi
done
set +e
(cd "$TMP_DIR" && "$AI_WF" new-spec >/dev/null 2>&1); rc_missing=$?
(cd "$TMP_DIR" && "$AI_WF" new-spec bad-slug --type invalid >/dev/null 2>&1); rc_invalid=$?
set -e
if [ "$rc_missing" -ne 2 ] || [ "$rc_invalid" -ne 2 ]; then
    fail "S1.3: expected exit 2 for missing slug ($rc_missing) and invalid --type ($rc_invalid)"
    var_ok=0
fi
if [ "$var_ok" -eq 1 ]; then
    pass "S1.3: all 5 brownfield variants byte-match and usage errors exit 2"
fi

# 7b. Spec 021 S21.1: every new spec opts in to review gates and records its baseline
gate_ok=1
GATE_REPO="$(cd "$(mktemp -d)" && pwd -P)"
git init -q "$GATE_REPO"
(cd "$GATE_REPO" && "$AI_WF" new-spec unborn >/dev/null)
grep -Fxq -- '- **Baseline Commit:** `none`' "$GATE_REPO/specs/unborn/spec.md" || { fail "S21.1: repository without commits should record 'none'"; gate_ok=0; }
git -C "$GATE_REPO" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m init
gate_head="$(git -C "$GATE_REPO" rev-parse HEAD)"
for vtype in feature refactor audit migration incident deprecation; do
    (cd "$GATE_REPO" && "$AI_WF" new-spec "g-$vtype" --type "$vtype" >/dev/null)
    f="$GATE_REPO/specs/g-$vtype/spec.md"
    if [ "$(grep -Fxc -- '- **Review Gate:** `auto`' "$f")" -ne 1 ] \
        || [ "$(grep -Fxc -- "- **Baseline Commit:** \`$gate_head\`" "$f")" -ne 1 ]; then
        fail "S21.1: --type $vtype lacks Review Gate or Baseline Commit"
        gate_ok=0
    fi
done
mkdir -p "$GATE_REPO/specs/_template"
printf '# Old\n\n- **Tier:** `Tier 2`\n- **Status:** `Draft`\n- **Created:** `<date>`\n' > "$GATE_REPO/specs/_template/spec.md"
(cd "$GATE_REPO" && "$AI_WF" new-spec from-old >/dev/null)
if ! grep -Fxq -- '- **Review Gate:** `auto`' "$GATE_REPO/specs/from-old/spec.md" \
    || ! grep -Fxq -- "- **Baseline Commit:** \`$gate_head\`" "$GATE_REPO/specs/from-old/spec.md"; then
    fail "S21.1: project templates that predate the fields should still receive them"
    gate_ok=0
fi
rm -rf "$GATE_REPO"
if [ "$gate_ok" -eq 1 ]; then
    pass "S21.1: new-spec writes Review Gate and Baseline Commit for every type, with 'none' fallback and old project templates"
fi

# 8. Spec 001 S1.4: Non-destructive bootstrap preserves custom Makefile and AGENTS.md
TMP_EXIST="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR" "$TMP_EXIST"' EXIT
printf '# custom makefile\n' > "$TMP_EXIST/Makefile"
printf '# custom agents\n' > "$TMP_EXIST/AGENTS.md"
sha_mk_before="$(sha256sum "$TMP_EXIST/Makefile" | awk '{print $1}')"
sha_ag_before="$(sha256sum "$TMP_EXIST/AGENTS.md" | awk '{print $1}')"
"$REPO_ROOT/bin/project-bootstrap" "$TMP_EXIST" >/dev/null
sha_mk_after="$(sha256sum "$TMP_EXIST/Makefile" | awk '{print $1}')"
sha_ag_after="$(sha256sum "$TMP_EXIST/AGENTS.md" | awk '{print $1}')"
if [ "$sha_mk_before" = "$sha_mk_after" ] && [ "$sha_ag_before" = "$sha_ag_after" ]; then
    pass "S1.4: project-bootstrap preserves existing Makefile and AGENTS.md byte-identically"
else
    fail "S1.4: project-bootstrap overwrote existing files"
fi

# 9. Spec 005 S5.1: STRIDE & C4 optional templates (positive + negative verification)
validate_stride_template() {
    local f="$1"
    [ -f "$f" ] || return 1
    for heading in "### Spoofing" "### Tampering" "### Repudiation" "### Information Disclosure" "### Denial of Service" "### Elevation of Privilege"; do
        grep -Fq "$heading" "$f" || return 1
    done
    grep -Fq "Mitigation Status" "$f" || return 1
    return 0
}

STRIDE_TPL="$REPO_ROOT/templates-optional/architect/threat-model-stride.md"
C4_TPL="$REPO_ROOT/templates-optional/architect/architecture-c4.md"
BAD_STRIDE="$TMP_DIR/bad-stride.md"
grep -v "Denial of Service" "$STRIDE_TPL" > "$BAD_STRIDE" 2>/dev/null || true

if validate_stride_template "$STRIDE_TPL" \
    && ! validate_stride_template "$BAD_STRIDE" \
    && [ -f "$C4_TPL" ] \
    && grep -Fq '```mermaid' "$C4_TPL" \
    && grep -Fq "import-linter" "$C4_TPL" \
    && grep -Fq "dependency-cruiser" "$C4_TPL" \
    && grep -Fq "ArchUnit" "$C4_TPL"; then
    pass "S5.1: STRIDE (positive + negative) and C4-as-code + fitness-function templates valid"
else
    fail "S5.1: STRIDE or C4 template validation failed"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
