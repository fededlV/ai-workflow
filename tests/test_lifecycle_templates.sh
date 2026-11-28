#!/usr/bin/env bash
# Spec 012 verification suite: API breaking-change CI, Data/DBA templates, Diataxis docs, lifecycle, and docs DoD.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS_COUNT=0
FAIL_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }
skip() { printf 'SKIP: %s\n' "$1"; }

check_tokens() {
    local file="$1"
    shift
    if [ ! -s "$file" ]; then
        fail "Missing or empty template: $file"
        return 1
    fi
    local ok=1
    for tok in "$@"; do
        if ! grep -Fq "$tok" "$file"; then
            fail "Missing required token [$tok] in $file"
            ok=0
        fi
    done
    [ "$ok" -eq 1 ]
}

# S12.1a: API & Data templates
s12_1a_ok=1
check_tokens "$REPO_ROOT/packs/api/files/docs/api-contract-checklist.md" "## Contract-First OpenAPI & AsyncAPI" || s12_1a_ok=0
check_tokens "$REPO_ROOT/packs/api/files/docs/api-versioning-sunset.md" "## Versioning Policy" "## Deprecation & Sunset Headers" "Sunset" "Deprecation" || s12_1a_ok=0
check_tokens "$REPO_ROOT/packs/data/files/docs/db-migration-plan.md" "## Expand" "## Migrate" "## Contract" "## Rollback" || s12_1a_ok=0
check_tokens "$REPO_ROOT/packs/data/files/docs/backup-restore-drill.md" "## Backup & Restore Drill" "## RPO/RTO Verification" || s12_1a_ok=0
check_tokens "$REPO_ROOT/packs/data/files/docs/data-privacy-matrix.md" "## PII Classification" "## Retention & Right-to-Erasure" || s12_1a_ok=0
[ "$s12_1a_ok" -eq 1 ] && pass "S12.1a: API contract/versioning and Data migration/backup/PII templates verified"

# S12.2: Migration review prompt & packs schema
if [ -s "$REPO_ROOT/prompts/reviewer/data-migration-review.md" ] \
    && python3 "$REPO_ROOT/tests/validate_schemas.py" >/dev/null \
    && python3 "$REPO_ROOT/tests/verify_budgets.py" >/dev/null; then
    pass "S12.2: data-migration-review prompt, packs schema, and +0 global budget impact verified"
else
    fail "S12.2: schema or budget verification failed"
fi

# S12.3: Pinned OpenAPI breaking-change CI snippet (UniqueKeyLoader)
python3 - "$REPO_ROOT/packs/api/files/ci/openapi-diff.yml" << 'PYEOF'
import re, sys
from pathlib import Path
import yaml

class UniqueKeyLoader(yaml.SafeLoader):
    pass

def _construct_mapping(loader, node, deep=False):
    mapping = {}
    for k_node, v_node in node.value:
        key = loader.construct_object(k_node, deep=deep)
        if key in mapping:
            raise yaml.constructor.ConstructorError(
                "while constructing a mapping", node.start_mark,
                f"duplicate key: {key!r}", k_node.start_mark,
            )
        mapping[key] = loader.construct_object(v_node, deep=deep)
    return mapping

UniqueKeyLoader.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, _construct_mapping)

raw = Path(sys.argv[1]).read_text(encoding="utf-8")
data = yaml.load(raw, Loader=UniqueKeyLoader)
assert isinstance(data, dict) and data, "openapi-diff.yml empty"
assert "oasdiff/oasdiff-action@533dbf3adf9462a3f4fe58bd61231c977d837342" in raw, "missing pinned oasdiff-action SHA"
assert "oasdiff breaking" in raw, "missing oasdiff breaking reference"
assert not re.search(r"(:latest|@main|@master)\b", raw), "floating tag detected in openapi-diff.yml"
PYEOF
pass "S12.3: packs/api/files/ci/openapi-diff.yml valid unique-key YAML with SHA-pinned oasdiff breaking check"

if command -v oasdiff >/dev/null 2>&1; then
    oasdiff --version >/dev/null
    pass "S12.3b: local oasdiff CLI verified"
else
    skip "oasdiff not installed (offline static checks passed)"
fi

# S12.1b: Diataxis docs, README template, maintenance cadence, and decommission checklist
s12_1b_ok=1
check_tokens "$REPO_ROOT/packs/core/files/docs/tutorials/index.md" "# Tutorials" || s12_1b_ok=0
check_tokens "$REPO_ROOT/packs/core/files/docs/how-to/index.md" "# How-To Guides" || s12_1b_ok=0
check_tokens "$REPO_ROOT/packs/core/files/docs/reference/index.md" "# Reference" || s12_1b_ok=0
check_tokens "$REPO_ROOT/packs/core/files/docs/explanation/index.md" "# Explanation" || s12_1b_ok=0
check_tokens "$REPO_ROOT/packs/core/files/docs/maintenance-cadence.md" "## Maintenance Cadence" "## Feature Deprecation Policy" || s12_1b_ok=0
check_tokens "$REPO_ROOT/packs/core/files/docs/decommission-checklist.md" "## Decommission Steps" "infra" "secrets" "retention" "DNS" "monitors" "archive" "ADR" || s12_1b_ok=0
check_tokens "$REPO_ROOT/templates/README.md" "## Quickstart" "## Documentation (Diátaxis)" "AGENTS.md" || s12_1b_ok=0
[ "$s12_1b_ok" -eq 1 ] && pass "S12.1b: Diataxis index files, README template, maintenance cadence, and decommission checklist verified"

# S12.4: adversarial-diff-review v2 (source: manual) with Documentation DoD
resolved_adv="$(AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" prompts resolve reviewer/adversarial-diff-review)"
meta_adv="$(AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" prompts resolve reviewer/adversarial-diff-review --meta)"
if printf '%s' "$resolved_adv" | grep -Fq "Documentation DoD" \
    && [ "$meta_adv" = "reviewer/adversarial-diff-review@v2" ] \
    && grep -Fq "source: manual" "$REPO_ROOT/prompts/reviewer/adversarial-diff-review.md"; then
    pass "S12.4: adversarial-diff-review v2 (source: manual) resolves with Documentation DoD check"
else
    fail "S12.4: adversarial-diff-review v2 check failed (meta=$meta_adv)"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
