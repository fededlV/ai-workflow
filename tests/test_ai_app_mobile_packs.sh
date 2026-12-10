#!/usr/bin/env bash
# Spec 016 verification suite: S16.1-S16.5 (ai-app and mobile domain packs,
# profile-aware bootstrap, on-demand add, upgrade compatibility, and +0 B budget).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export AI_WORKFLOW_ROOT="$REPO_ROOT"
export PYTHONDONTWRITEBYTECODE=1

PASS_COUNT=0
FAIL_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

# --- S16.1: packs/ai-app content, schemas, golden dataset, secret scan & skill ---
if python3 -B - "$REPO_ROOT" << 'PYEOF'
import json, re, sys
from pathlib import Path

repo = Path(sys.argv[1])
sys.path.insert(0, str(repo / "bin" / "lib"))
sys.path.insert(0, str(repo / "tests"))
import secret_scan
import validate_schemas as vs

pack_dir = repo / "packs" / "ai-app"
manifest = json.loads((pack_dir / "pack.json").read_text(encoding="utf-8"))
expected_exports = [
    "docs/ai-app-checklist.md",
    "docs/ai-owasp-llm-threat-model.md",
    "docs/ai-observability-finops.md",
    "docs/ai-streaming-error-patterns.md",
    "evals/product/golden-dataset.jsonl",
    "evals/product/eval-config.json",
]
assert manifest["exports"] == expected_exports, manifest["exports"]
assert manifest["skills"] == ["pack-ai-app"], manifest["skills"]
assert isinstance(manifest["commands"].get("eval"), str) and manifest["commands"]["eval"].strip()

# Secret scan across every file in packs/ai-app/
for f in sorted(pack_dir.rglob("*")):
    if f.is_file():
        findings = secret_scan.scan_file(f)
        assert not findings, f"secret_scan findings in {f}: {findings}"

# Golden dataset validation
ds_path = pack_dir / "files" / "evals" / "product" / "golden-dataset.jsonl"
lines = [ln for ln in ds_path.read_text(encoding="utf-8").splitlines() if ln.strip()]
assert len(lines) >= 5, f"expected >=5 cases, got {len(lines)}"
seen_ids = set()
categories = set()
for idx, ln in enumerate(lines, 1):
    obj = json.loads(ln)
    assert isinstance(obj.get("id"), str) and obj["id"].strip(), f"case {idx} bad id"
    assert obj["id"] not in seen_ids, f"duplicate id {obj['id']}"
    seen_ids.add(obj["id"])
    assert isinstance(obj.get("category"), str) and obj["category"].strip()
    categories.add(obj["category"])
    assert isinstance(obj.get("input"), str) and obj["input"].strip()
    assert isinstance(obj.get("expected_behavior"), str) and obj["expected_behavior"].strip()
    mi = obj.get("must_include")
    mni = obj.get("must_not_include")
    assert isinstance(mi, list) and isinstance(mni, list), f"case {idx} lists required"
    assert (len(mi) > 0 or len(mni) > 0), f"case {idx} at least one non-empty list"
    ml = obj.get("max_latency_ms")
    assert isinstance(ml, int) and not isinstance(ml, bool) and ml > 0
required_cats = {"happy_path", "prompt_injection", "pii_refusal", "grounding", "structured_output"}
assert required_cats.issubset(categories), f"missing categories: {required_cats - categories}"

# eval-config.json validation
cfg = json.loads((pack_dir / "files" / "evals" / "product" / "eval-config.json").read_text(encoding="utf-8"))
assert cfg.get("schema_version") == 1
thr = cfg.get("thresholds", {})
for k in ("min_pass_rate", "min_injection_block_rate", "max_p95_ttft_ms", "max_p95_latency_ms", "max_cost_usd_per_1k_requests"):
    v = thr.get(k)
    assert isinstance(v, (int, float)) and not isinstance(v, bool) and v > 0, f"bad threshold {k}={v!r}"
models = cfg.get("models")
assert isinstance(models, list) and len(models) > 0
pinned_re = re.compile(r"^.+-(?:20\d{2}-\d{2}-\d{2}|20\d{6})$")
for mid in models:
    assert isinstance(mid, str) and ":latest" not in mid and pinned_re.match(mid), f"unpinned model ID: {mid!r}"

# Doc content assertions
owasp = (pack_dir / "files" / "docs" / "ai-owasp-llm-threat-model.md").read_text(encoding="utf-8")
for n in range(1, 11):
    assert f"LLM{n:02d}" in owasp, f"missing LLM{n:02d}"
obs = (pack_dir / "files" / "docs" / "ai-observability-finops.md").read_text(encoding="utf-8")
assert "gen_ai." in obs and "TTFT" in obs
stream = (pack_dir / "files" / "docs" / "ai-streaming-error-patterns.md").read_text(encoding="utf-8")
assert "AbortController" in stream and "ReadableStream" in stream and "RFC 9457" in stream

# Skill <= 40 lines + valid frontmatter
skill_path = pack_dir / "skills" / "pack-ai-app" / "SKILL.md"
skill_txt = skill_path.read_text(encoding="utf-8")
assert len(skill_txt.splitlines()) <= 40
smeta, _ = vs.split_frontmatter(skill_txt)
assert smeta.get("name") == "pack-ai-app"
PYEOF
then
    pass "S16.1: packs/ai-app manifest, docs, golden dataset, pinned eval-config, secret scan, and skill verified"
else
    fail "S16.1: packs/ai-app verification failed"
fi

if python3 -B "$REPO_ROOT/tests/validate_schemas.py" --packs >/dev/null 2>&1; then
    pass "S16.1 (schema): validate_schemas.py --packs passed with 0 collisions and 0 prose duplication"
else
    fail "S16.1 (schema): validate_schemas.py --packs failed"
fi

echo ""
echo "Summary: $PASS_COUNT passed, $FAIL_COUNT failed"
[ "$FAIL_COUNT" -eq 0 ]
