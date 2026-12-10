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

# --- S16.2: packs/mobile content, schemas, EAS config, Maestro smoke, secret scan & skill ---
if python3 -B - "$REPO_ROOT" << 'PYEOF'
import json, re, sys
from pathlib import Path
import yaml

repo = Path(sys.argv[1])
sys.path.insert(0, str(repo / "bin" / "lib"))
sys.path.insert(0, str(repo / "tests"))
import secret_scan
import validate_schemas as vs

pack_dir = repo / "packs" / "mobile"
manifest = json.loads((pack_dir / "pack.json").read_text(encoding="utf-8"))
expected_exports = [
    "docs/mobile-quality-checklist.md",
    "docs/mobile-security-permissions.md",
    "docs/mobile-deep-links.md",
    "docs/mobile-testing-release.md",
    "eas.json.example",
    "e2e/maestro/smoke.yaml",
]
assert manifest["exports"] == expected_exports, manifest["exports"]
assert manifest["skills"] == ["pack-mobile-rn"], manifest["skills"]
assert manifest["commands"].get("e2e") == "maestro test e2e/maestro/smoke.yaml"

# Secret scan across every file in packs/mobile/
for f in sorted(pack_dir.rglob("*")):
    if f.is_file():
        findings = secret_scan.scan_file(f)
        assert not findings, f"secret_scan findings in {f}: {findings}"

# eas.json.example validation
eas = json.loads((pack_dir / "files" / "eas.json.example").read_text(encoding="utf-8"))
assert eas.get("cli", {}).get("appVersionSource") == "remote"
build = eas.get("build", {})
channels = set()
secret_key_re = re.compile(r"(?i)(KEY|TOKEN|SECRET|PASSWORD)")
for prof in ("development", "preview", "production"):
    assert isinstance(build.get(prof), dict), f"missing build.{prof}"
    ch = build[prof].get("channel")
    assert isinstance(ch, str) and ch.strip(), f"missing channel in build.{prof}"
    channels.add(ch)
    for ek, ev in (build[prof].get("env") or {}).items():
        if secret_key_re.search(str(ek)):
            assert not str(ev).strip(), f"non-empty secret env {ek} in build.{prof}"
assert len(channels) == 3, f"channels must be distinct: {channels}"
assert build["production"].get("autoIncrement") is True

# e2e/maestro/smoke.yaml validation (2-document Maestro flow)
maestro_docs = list(yaml.safe_load_all((pack_dir / "files" / "e2e" / "maestro" / "smoke.yaml").read_text(encoding="utf-8")))
assert len(maestro_docs) == 2, f"expected 2 YAML docs, got {len(maestro_docs)}"
assert isinstance(maestro_docs[0], dict) and isinstance(maestro_docs[0].get("appId"), str) and maestro_docs[0]["appId"].strip()
steps = maestro_docs[1]
assert isinstance(steps, list) and len(steps) >= 2
has_launch = any((s == "launchApp") or (isinstance(s, dict) and "launchApp" in s) for s in steps)
has_assert = any((s == "assertVisible") or (isinstance(s, dict) and "assertVisible" in s) for s in steps)
assert has_launch and has_assert, f"maestro steps missing launchApp/assertVisible: {steps}"

# Doc content assertions
sec = (pack_dir / "files" / "docs" / "mobile-security-permissions.md").read_text(encoding="utf-8")
for tok in ("expo-secure-store", "Keychain", "Keystore", "AsyncStorage", "EXPO_PUBLIC_", "PrivacyInfo.xcprivacy"):
    assert tok in sec, f"missing {tok} in mobile-security-permissions.md"
dl = (pack_dir / "files" / "docs" / "mobile-deep-links.md").read_text(encoding="utf-8")
assert "apple-app-site-association" in dl and "assetlinks.json" in dl
tr = (pack_dir / "files" / "docs" / "mobile-testing-release.md").read_text(encoding="utf-8")
for tok in ("runtimeVersion", "EAS", "Maestro", "Detox"):
    assert tok in tr, f"missing {tok} in mobile-testing-release.md"

# Skill <= 40 lines + valid frontmatter
skill_path = pack_dir / "skills" / "pack-mobile-rn" / "SKILL.md"
skill_txt = skill_path.read_text(encoding="utf-8")
assert len(skill_txt.splitlines()) <= 40
smeta, _ = vs.split_frontmatter(skill_txt)
assert smeta.get("name") == "pack-mobile-rn"
PYEOF
then
    pass "S16.2: packs/mobile manifest, docs, EAS config, Maestro flow, secret scan, and skill verified"
else
    fail "S16.2: packs/mobile verification failed"
fi

# --- Helpers for S16.3-S16.5 ---
AI_WF="$REPO_ROOT/bin/ai-workflow"
TMP_BASE="$(mktemp -d)"
trap 'rm -rf "$TMP_BASE"' EXIT
ISO_HOME="$TMP_BASE/iso_home"
mkdir -p "$ISO_HOME"

init_git_repo() {
    local dir="$1"
    local remote_url="${2:-https://github.com/example/demo.git}"
    local commits="${3:-8}"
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

# --- S16.3: Profile-aware bootstrap (minimal / standard / full) & multi-domain minimal budget ---
AI_REPO="$TMP_BASE/ai_repo"
init_git_repo "$AI_REPO"
printf '{"name":"ai-demo","dependencies":{"openai":"^4.70.0"}}\n' > "$AI_REPO/package.json"

RN_REPO="$TMP_BASE/rn_repo"
init_git_repo "$RN_REPO"
printf '{"name":"rn-demo","dependencies":{"react":"18.3.1","react-native":"0.76.0","expo":"~52.0.0"}}\n' > "$RN_REPO/package.json"

COMBO_REPO="$TMP_BASE/combo_repo"
init_git_repo "$COMBO_REPO"
printf '{"name":"combo-demo","dependencies":{"react":"18.3.1","react-native":"0.76.0","expo":"~52.0.0","openai":"^4.70.0"}}\n' > "$COMBO_REPO/package.json"

if python3 -B - "$REPO_ROOT" "$AI_WF" "$ISO_HOME" "$AI_REPO" "$RN_REPO" "$COMBO_REPO" << 'PYEOF'
import json, os, re, subprocess, sys
from pathlib import Path

repo, ai_wf, iso_home, ai_repo, rn_repo, combo_repo = sys.argv[1:7]
env = dict(os.environ, HOME=iso_home, AI_WORKFLOW_ROOT=repo)

def run_init(target, profile):
    res = subprocess.run([ai_wf, "init", target, "--profile", profile, "--dry-run"],
                         env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True)
    assert res.returncode == 0, f"init {profile} failed: {res.stdout}\n{res.stderr}"
    created = set(re.findall(r"\[CREATE\]\s+(\S+)", res.stdout))
    return res.stdout, created

ai_exports = set(json.loads((Path(repo) / "packs/ai-app/pack.json").read_text())["exports"])
mob_exports = set(json.loads((Path(repo) / "packs/mobile/pack.json").read_text())["exports"])
ai_skills = {".agents/skills/pack-ai-app/SKILL.md", ".claude/skills/pack-ai-app/SKILL.md"}
mob_skills = {".agents/skills/pack-mobile-rn/SKILL.md", ".claude/skills/pack-mobile-rn/SKILL.md"}

# minimal
out, c_ai_min = run_init(ai_repo, "minimal")
assert ai_skills.issubset(c_ai_min) and not (c_ai_min & ai_exports), c_ai_min
out, c_rn_min = run_init(rn_repo, "minimal")
assert mob_skills.issubset(c_rn_min) and not (c_rn_min & mob_exports), c_rn_min
assert len(c_rn_min) == 9, f"expected 9 for RN minimal in-progress, got {len(c_rn_min)}: {sorted(c_rn_min)}"
out, c_combo_min = run_init(combo_repo, "minimal")
assert "Selected packs: [core,lang-ts,ai-app,mobile]" in out, out
assert (ai_skills | mob_skills).issubset(c_combo_min)
assert not (c_combo_min & (ai_exports | mob_exports))
assert len(c_combo_min) == 11, f"expected 11 for RN+AI minimal in-progress, got {len(c_combo_min)}: {sorted(c_combo_min)}"

# standard: exact subset of pack exports == {checklist} + 2 skill copies
_, c_ai_std = run_init(ai_repo, "standard")
assert (c_ai_std & ai_exports) == {"docs/ai-app-checklist.md"}, c_ai_std & ai_exports
assert ai_skills.issubset(c_ai_std)
_, c_rn_std = run_init(rn_repo, "standard")
assert (c_rn_std & mob_exports) == {"docs/mobile-quality-checklist.md"}, c_rn_std & mob_exports
assert mob_skills.issubset(c_rn_std)

# full: all 6 exports + 2 skill copies
_, c_ai_full = run_init(ai_repo, "full")
assert ai_exports.issubset(c_ai_full) and ai_skills.issubset(c_ai_full)
_, c_rn_full = run_init(rn_repo, "full")
assert mob_exports.issubset(c_rn_full) and mob_skills.issubset(c_rn_full)
PYEOF
then
    pass "S16.3: minimal (RN=9, RN+AI=11), standard (exact checklist+skills), and full (6 exports+skills) verified"
else
    fail "S16.3: profile-aware bootstrap verification failed"
fi

# --- S16.4: On-demand ai-workflow add ai-app|mobile, --force backup, nested symlink exit 6, +0 B budget ---
OUTSIDE_DIR="$TMP_BASE/outside_target"
mkdir -p "$OUTSIDE_DIR"

if python3 -B - "$REPO_ROOT" "$AI_WF" "$ISO_HOME" "$TMP_BASE" "$OUTSIDE_DIR" << 'PYEOF'
import json, os, re, subprocess, sys
from pathlib import Path

repo, ai_wf, iso_home, tmp_base, outside_dir = sys.argv[1:6]
env = dict(os.environ, HOME=iso_home, AI_WORKFLOW_ROOT=repo)

for mod, checklist, sym_rel in (
    ("ai-app", "docs/ai-app-checklist.md", "evals"),
    ("mobile", "docs/mobile-quality-checklist.md", "e2e/maestro"),
):
    expected = set(json.loads((Path(repo) / f"packs/{mod}/pack.json").read_text())["exports"])
    tdir = Path(tmp_base) / f"add_{mod}"
    tdir.mkdir(parents=True, exist_ok=True)
    subprocess.run([ai_wf, "init", str(tdir), "--profile", "minimal", "--yes"],
                   env=env, stdin=subprocess.DEVNULL, check=True, capture_output=True)

    # 1. --dry-run lists exact pack.json exports with zero writes
    dr = subprocess.run([ai_wf, "add", mod, str(tdir), "--dry-run"], env=env, capture_output=True, text=True)
    assert dr.returncode == 0, dr.stderr
    listed = set(re.findall(r"\[CREATE\]\s+(\S+)", dr.stdout))
    assert listed == expected, f"{mod} dry-run mismatch: {listed} != {expected}"
    for rel in expected:
        assert not (tdir / rel).exists(), f"dry-run wrote {rel}"

    # 2. live add creates all 6 files
    live = subprocess.run([ai_wf, "add", mod, str(tdir)], env=env, capture_output=True, text=True)
    assert live.returncode == 0, live.stderr
    for rel in expected:
        assert (tdir / rel).is_file(), f"missing {rel}"

    # 3. second run is idempotent
    idem = subprocess.run([ai_wf, "add", mod, str(tdir)], env=env, capture_output=True, text=True)
    assert idem.returncode == 0 and "Done: 0 created, 0 overwritten, 6 preserved." in idem.stdout, idem.stdout

    # 4. --force overwrites modified file and backs up under isolated $ISO_HOME
    target_chk = tdir / checklist
    target_chk.write_text("# modified locally\n", encoding="utf-8")
    frc = subprocess.run([ai_wf, "add", mod, str(tdir), "--force"], env=env, capture_output=True, text=True)
    assert frc.returncode == 0 and f"[OVERWRITE] {checklist}" in frc.stdout, frc.stdout
    bdirs = list((Path(iso_home) / ".ai-setup-backup").glob(f"add-{mod}-*"))
    assert bdirs and any((bd / checklist).is_file() for bd in bdirs), f"missing backup in {bdirs}"

    # 5. nested symlink destination exits 6 (BOUNDARY_VIOLATION) with zero writes
    sdir = Path(tmp_base) / f"sym_{mod}"
    sdir.mkdir(parents=True, exist_ok=True)
    sym_path = sdir / sym_rel
    sym_path.parent.mkdir(parents=True, exist_ok=True)
    os.symlink(outside_dir, sym_path)
    sres = subprocess.run([ai_wf, "add", mod, str(sdir)], env=env, capture_output=True, text=True)
    assert sres.returncode == 6 and "BOUNDARY_VIOLATION" in sres.stderr, f"{mod} sym rc={sres.returncode}: {sres.stderr}"
    assert not list(Path(outside_dir).iterdir()), "symlink write escaped into outside_dir"
PYEOF
then
    pass "S16.4 (add): dry-run, live add, idempotency, --force isolated backup, and nested symlink exit 6 verified"
else
    fail "S16.4 (add): ai-workflow add ai-app|mobile verification failed"
fi

if python3 -B "$REPO_ROOT/tests/verify_budgets.py" >/dev/null 2>&1 \
    && git -C "$REPO_ROOT" diff --quiet fda1b6d..HEAD -- GLOBAL_RULES.md rules/ plugins/sdlc-studio/skills/ \
    && git -C "$REPO_ROOT" diff --quiet -- GLOBAL_RULES.md rules/ plugins/sdlc-studio/skills/; then
    pass "S16.4 (budget): verify_budgets.py passes and +0 B change in GLOBAL_RULES.md, rules/, and global skills vs fda1b6d"
else
    fail "S16.4 (budget): global budget or +0 B diff check failed"
fi

# --- S16.5: ai-workflow upgrade across minimal, standard, and legacy v3.1.0 (no profile) ---
UP_MIN="$TMP_BASE/up_min"
init_git_repo "$UP_MIN"
printf '{"name":"up-min","dependencies":{"react":"18.3.1","react-native":"0.76.0","expo":"~52.0.0"}}\n' > "$UP_MIN/package.json"

UP_STD="$TMP_BASE/up_std"
init_git_repo "$UP_STD"
printf '{"name":"up-std","dependencies":{"openai":"^4.70.0"}}\n' > "$UP_STD/package.json"

UP_LEG="$TMP_BASE/up_leg"
init_git_repo "$UP_LEG"
printf '{"name":"up-leg","dependencies":{"react":"18.3.1","react-native":"0.76.0","expo":"~52.0.0"}}\n' > "$UP_LEG/package.json"

if python3 -B - "$REPO_ROOT" "$AI_WF" "$ISO_HOME" "$UP_MIN" "$UP_STD" "$UP_LEG" << 'PYEOF'
import json, os, re, shutil, subprocess, sys
from pathlib import Path

repo, ai_wf, iso_home, up_min, up_std, up_leg = sys.argv[1:7]
env = dict(os.environ, HOME=iso_home, AI_WORKFLOW_ROOT=repo)

ai_exports = set(json.loads((Path(repo) / "packs/ai-app/pack.json").read_text())["exports"])
mob_exports = set(json.loads((Path(repo) / "packs/mobile/pack.json").read_text())["exports"])
ai_skills = {".agents/skills/pack-ai-app/SKILL.md", ".claude/skills/pack-ai-app/SKILL.md"}
mob_skills = {".agents/skills/pack-mobile-rn/SKILL.md", ".claude/skills/pack-mobile-rn/SKILL.md"}

# (a) Pre-016 minimal RN/Expo repo
subprocess.run([ai_wf, "init", up_min, "--profile", "minimal", "--yes"], env=env, stdin=subprocess.DEVNULL, check=True, capture_output=True)
shutil.rmtree(Path(up_min) / ".agents/skills/pack-mobile-rn")
shutil.rmtree(Path(up_min) / ".claude/skills/pack-mobile-rn")
dr_a = subprocess.run([ai_wf, "upgrade", up_min, "--dry-run"], env=env, capture_output=True, text=True)
assert dr_a.returncode == 0, dr_a.stderr
created_a = set(re.findall(r"\[CREATE\]\s+(\S+)", dr_a.stdout))
assert created_a == mob_skills, f"(a) expected only mob_skills, got {created_a}"
lv_a = subprocess.run([ai_wf, "upgrade", up_min], env=env, capture_output=True, text=True)
assert lv_a.returncode == 0, lv_a.stderr
for rel in mob_skills:
    assert (Path(up_min) / rel).is_file()
for rel in mob_exports:
    assert not (Path(up_min) / rel).exists(), f"(a) minimal upgrade must not create {rel}"

# (b) Pre-016 standard AI-App repo
subprocess.run([ai_wf, "init", up_std, "--profile", "standard", "--yes"], env=env, stdin=subprocess.DEVNULL, check=True, capture_output=True)
shutil.rmtree(Path(up_std) / ".agents/skills/pack-ai-app")
shutil.rmtree(Path(up_std) / ".claude/skills/pack-ai-app")
(Path(up_std) / "docs/ai-app-checklist.md").unlink()
dr_b = subprocess.run([ai_wf, "upgrade", up_std, "--dry-run"], env=env, capture_output=True, text=True)
assert dr_b.returncode == 0, dr_b.stderr
created_b = set(re.findall(r"\[CREATE\]\s+(\S+)", dr_b.stdout))
expected_b = {"docs/ai-app-checklist.md"} | ai_skills
assert created_b == expected_b, f"(b) expected {expected_b}, got {created_b}"
lv_b = subprocess.run([ai_wf, "upgrade", up_std], env=env, capture_output=True, text=True)
assert lv_b.returncode == 0, lv_b.stderr
for rel in expected_b:
    assert (Path(up_std) / rel).is_file()
for rel in (ai_exports - {"docs/ai-app-checklist.md"}):
    assert not (Path(up_std) / rel).exists(), f"(b) standard upgrade must not create {rel}"

# (c) Legacy v3.1.0 manifest (no profile -> defaults to full) + custom AGENTS.md preserved
custom_agents = "# Custom User AGENTS.md — DO NOT OVERWRITE\n"
(Path(up_leg) / "AGENTS.md").write_text(custom_agents, encoding="utf-8")
(Path(up_leg) / ".ai-workflow.yml").write_text(
    'workflow_version: "3.1.0"\npacks:\n  - core\n  - lang-ts\n  - mobile\n',
    encoding="utf-8",
)
dr_c = subprocess.run([ai_wf, "upgrade", up_leg, "--dry-run"], env=env, capture_output=True, text=True)
assert dr_c.returncode == 0, dr_c.stderr
created_c = set(re.findall(r"\[CREATE\]\s+(\S+)", dr_c.stdout))
assert (mob_exports | mob_skills).issubset(created_c), f"(c) missing mobile files in {created_c}"
lv_c = subprocess.run([ai_wf, "upgrade", up_leg], env=env, capture_output=True, text=True)
assert lv_c.returncode == 0, lv_c.stderr
for rel in (mob_exports | mob_skills):
    assert (Path(up_leg) / rel).is_file(), f"(c) missing {rel}"
assert (Path(up_leg) / "AGENTS.md").read_text(encoding="utf-8") == custom_agents
PYEOF
then
    pass "S16.5: ai-workflow upgrade verified across minimal, standard, and legacy v3.1.0 (full) repos"
else
    fail "S16.5: ai-workflow upgrade verification failed"
fi

echo ""
echo "Summary: $PASS_COUNT passed, $FAIL_COUNT failed"
[ "$FAIL_COUNT" -eq 0 ]
