#!/usr/bin/env python3
"""Schema validator for AI-Workflow v2.5 prompts, skills, and anti-duplication."""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from pathlib import Path
from typing import Any

import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT / "bin" / "lib"))
import specialists  # noqa: E402
import tool_compat  # noqa: E402

ALLOWED_PLUGIN_KEYS = {
    "name",
    "version",
    "description",
    "displayName",
    "author",
    "license",
    "keywords",
    "homepage",
    "repository",
    "logo",
    "category",
    "suggestedPrompts",
    "skills",
    "extensions",
    "disabled",
    "$schema",
}

ALLOWED_SKILL_FRONTMATTER_KEYS = {
    "name",
    "description",
    "license",
    "compatibility",
    "metadata",
    "allowed-tools",
}

REQUIRED_SKILLS = [
    "sdlc-intake-and-spec",
    "sdlc-model-router",
    "sdlc-tdd-builder",
    "sdlc-qa-and-browser",
    "sdlc-security-and-adversarial-review",
    "sdlc-release-and-observability",
    "sdlc-testing-strategy",
    "sdlc-orchestrator",
    "sdlc-code-intelligence",
    "sdlc-software-design",
]

SKILL_MAX_LINES = {
    "sdlc-model-router": 35,
    "sdlc-testing-strategy": 40,
    "sdlc-orchestrator": 55,
    "sdlc-code-intelligence": 50,
}

CBM_READONLY_TOOLS: tuple[str, ...] = (
    "search_graph",
    "get_code_snippet",
    "trace_path",
    "detect_changes",
    "get_architecture",
    "query_graph",
    "search_code",
    "get_graph_schema",
    "list_projects",
    "index_status",
)
CBM_MUTATING_TOOLS: tuple[str, ...] = (
    "index_repository",
    "delete_project",
    "manage_adr",
    "ingest_traces",
)

RETIRED_MODEL_PATTERNS: tuple[re.Pattern[str], ...] = (
    re.compile(r"gemini-4-argon", re.IGNORECASE),
    re.compile(r"gemini-3\.8-flash", re.IGNORECASE),
    re.compile(r"\bArgon\b", re.IGNORECASE),
    re.compile(r"3\.8\s+Flash", re.IGNORECASE),
)


def validate_no_retired_models(targets: list[Path]) -> list[str]:
    errors: list[str] = []
    repo_resolved = REPO_ROOT.resolve()
    for target in targets:
        if not target.is_file():
            continue
        try:
            label = target.resolve().relative_to(repo_resolved).as_posix()
        except ValueError:
            label = str(target)
        for lineno, line in enumerate(target.read_text(encoding="utf-8").splitlines(), start=1):
            matched_spans: list[tuple[int, int]] = []
            for pat in RETIRED_MODEL_PATTERNS:
                for m in pat.finditer(line):
                    span = m.span()
                    if any(s <= span[0] and span[1] <= e for s, e in matched_spans):
                        continue
                    matched_spans.append(span)
                    errors.append(f"{label}:{lineno}: retired model token '{m.group(0)}'")
    return errors


RETIRED_CODEGRAPH_RE = re.compile(r"(?<![A-Za-z0-9])codegraph(?![A-Za-z0-9])", re.IGNORECASE)


def validate_no_retired_codegraph(targets: list[Path]) -> list[str]:
    errors: list[str] = []
    repo_resolved = REPO_ROOT.resolve()
    for target in targets:
        if not target.is_file():
            continue
        try:
            label = target.resolve().relative_to(repo_resolved).as_posix()
        except ValueError:
            label = str(target)
        for lineno, line in enumerate(target.read_text(encoding="utf-8").splitlines(), start=1):
            for m in RETIRED_CODEGRAPH_RE.finditer(line):
                errors.append(f"{label}:{lineno}: retired codegraph token '{m.group(0)}'")
    return errors

SEMVER_RE = re.compile(r"^[0-9]+\.[0-9]+\.[0-9]+([+-][0-9A-Za-z.-]+)?$")
SKILL_NAME_RE = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")

REQUIRED_PROMPT_IDS = [
    "architect/spec-challenge",
    "architect/adr-draft",
    "builder/tdd-slice",
    "builder/hotfix-tier1",
    "reviewer/adversarial-diff-review",
    "reviewer/security-audit",
    "qa/browser-e2e",
]

ALLOWED_PROMPT_KEYS = {
    "id",
    "model_targets",
    "current",
    "pinned",
    "max_lines",
    "versions",
}
REQUIRED_VERSION_KEYS = {"version", "created", "source", "status"}
OPTIONAL_VERSION_KEYS = {"task", "rdd_receipt", "finding_category", "metric_delta"}
ALLOWED_VERSION_KEYS = REQUIRED_VERSION_KEYS | OPTIONAL_VERSION_KEYS
ALLOWED_SOURCES = {"initial", "retro", "manual"}
ALLOWED_STATUSES = {"accepted", "pending_review", "reverted"}
VERSION_HEADING_RE = re.compile(r"^## (v[0-9]+)$")


def split_frontmatter(text: str) -> tuple[dict[str, Any], str]:
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        raise ValueError("Missing opening YAML frontmatter delimiter '---'")
    end_idx = None
    for idx in range(1, len(lines)):
        if lines[idx].strip() == "---":
            end_idx = idx
            break
    if end_idx is None:
        raise ValueError("Missing closing YAML frontmatter delimiter '---'")
    raw_yaml = "\n".join(lines[1:end_idx])
    data = yaml.safe_load(raw_yaml)
    if not isinstance(data, dict):
        raise ValueError("YAML frontmatter must parse to a mapping")
    body = "\n".join(lines[end_idx + 1 :])
    return data, body


def parse_version_sections(body: str) -> dict[str, list[str]]:
    sections: dict[str, list[str]] = {}
    current_ver: str | None = None
    for line in body.splitlines():
        m = VERSION_HEADING_RE.match(line)
        if m:
            ver = m.group(1)
            if ver in sections:
                raise ValueError(f"Duplicate version section heading '## {ver}'")
            sections[ver] = []
            current_ver = ver
        elif current_ver is not None:
            sections[current_ver].append(line)
    return sections


def validate_prompt_file(path: Path, prompts_dir: Path) -> list[str]:
    errors: list[str] = []
    rel_id = path.relative_to(prompts_dir).with_suffix("").as_posix()
    try:
        meta, body = split_frontmatter(path.read_text(encoding="utf-8"))
    except Exception as exc:
        return [f"{rel_id}: {exc}"]

    keys = set(meta.keys())
    extra_keys = keys - ALLOWED_PROMPT_KEYS
    missing_keys = ALLOWED_PROMPT_KEYS - keys
    if extra_keys:
        errors.append(f"{rel_id}: disallowed frontmatter keys: {sorted(extra_keys)}")
    if missing_keys:
        errors.append(f"{rel_id}: missing frontmatter keys: {sorted(missing_keys)}")

    if meta.get("id") != rel_id:
        errors.append(f"{rel_id}: frontmatter id '{meta.get('id')}' != '{rel_id}'")

    if meta.get("max_lines") != 60:
        errors.append(f"{rel_id}: max_lines must be 60, got {meta.get('max_lines')!r}")

    if not isinstance(meta.get("model_targets"), list) or not meta["model_targets"]:
        errors.append(f"{rel_id}: model_targets must be a non-empty list")

    versions = meta.get("versions")
    if not isinstance(versions, list) or not versions:
        errors.append(f"{rel_id}: versions must be a non-empty list")
        return errors

    declared_versions: set[str] = set()
    for i, entry in enumerate(versions):
        if not isinstance(entry, dict):
            errors.append(f"{rel_id}: versions[{i}] must be a mapping")
            continue
        ekeys = set(entry.keys())
        missing_v = REQUIRED_VERSION_KEYS - ekeys
        extra_v = ekeys - ALLOWED_VERSION_KEYS
        if missing_v:
            errors.append(f"{rel_id}: versions[{i}] missing keys: {sorted(missing_v)}")
        if extra_v:
            errors.append(f"{rel_id}: versions[{i}] disallowed keys: {sorted(extra_v)}")
        ver = entry.get("version")
        if not isinstance(ver, str) or not re.match(r"^v[0-9]+$", ver):
            errors.append(f"{rel_id}: versions[{i}].version invalid: {ver!r}")
        else:
            declared_versions.add(ver)
        if entry.get("source") not in ALLOWED_SOURCES:
            errors.append(f"{rel_id}: versions[{i}].source invalid: {entry.get('source')!r}")
        if entry.get("status") not in ALLOWED_STATUSES:
            errors.append(f"{rel_id}: versions[{i}].status invalid: {entry.get('status')!r}")

    try:
        sections = parse_version_sections(body)
    except ValueError as exc:
        errors.append(f"{rel_id}: {exc}")
        return errors

    max_lines = meta.get("max_lines", 60)
    if isinstance(max_lines, int):
        for ver, lines in sections.items():
            if len(lines) > max_lines:
                errors.append(
                    f"{rel_id}: section '## {ver}' has {len(lines)} lines (> max_lines={max_lines})"
                )

    current = meta.get("current")
    if current not in declared_versions or current not in sections:
        errors.append(f"{rel_id}: current '{current}' must exist in versions and body sections")

    pinned = meta.get("pinned")
    if pinned is not None and (pinned not in declared_versions or pinned not in sections):
        errors.append(f"{rel_id}: pinned '{pinned}' must exist in versions and body sections")

    for ver in declared_versions:
        if ver not in sections:
            errors.append(f"{rel_id}: declared version '{ver}' missing '## {ver}' section")

    return errors


def validate_prompts(prompts_dir: Path) -> int:
    errors: list[str] = []
    if not prompts_dir.is_dir():
        print(f"FAIL: prompts directory not found: {prompts_dir}", file=sys.stderr)
        return 1

    readme = prompts_dir / "README.md"
    if not readme.is_file():
        errors.append("prompts/README.md is missing")
    else:
        readme_text = readme.read_text(encoding="utf-8").lower()
        for token in ("15", "2-strike", "reverted", "rdd_findings_count", "fixup_diff_lines"):
            if token not in readme_text:
                errors.append(f"prompts/README.md missing required documentation token: '{token}'")

    for pid in REQUIRED_PROMPT_IDS:
        pfile = prompts_dir / f"{pid}.md"
        if not pfile.is_file():
            errors.append(f"Missing required prompt file: {pid}.md")

    prompt_files = sorted(prompts_dir.rglob("*.md"))
    for pfile in prompt_files:
        if pfile.name == "README.md":
            continue
        errors.extend(validate_prompt_file(pfile, prompts_dir))
    errors.extend(validate_no_retired_models(prompt_files))
    errors.extend(validate_no_retired_codegraph(prompt_files))

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    print(f"PASS: prompts schema validation ({len(REQUIRED_PROMPT_IDS)} required prompts + README.md)")
    return 0


def extract_prose_lines(text: str) -> set[str]:
    lines = text.splitlines()
    # Skip YAML frontmatter if present
    start = 0
    if lines and lines[0].strip() == "---":
        for idx in range(1, len(lines)):
            if lines[idx].strip() == "---":
                start = idx + 1
                break
    in_code = False
    prose: set[str] = set()
    for line in lines[start:]:
        s = line.strip()
        if s.startswith("```"):
            in_code = not in_code
            continue
        if in_code or not s:
            continue
        if s.startswith("#") or s.startswith("|") or s.startswith("---"):
            continue
        norm = re.sub(r"\s+", " ", s)
        if len(norm) >= 50:
            prose.add(norm)
    return prose


def validate_skills(plugin_dir: Path) -> int:
    errors: list[str] = []
    pjson = plugin_dir / "plugin.json"
    manifest: dict[str, Any] = {}
    if not pjson.is_file():
        errors.append(f"Missing plugin manifest: {pjson}")
    else:
        try:
            manifest = json.loads(pjson.read_text(encoding="utf-8"))
        except Exception as exc:
            errors.append(f"Invalid JSON in plugin.json: {exc}")
            manifest = {}
        if not isinstance(manifest, dict):
            errors.append("plugin.json must be a JSON object")
        else:
            extra = set(manifest.keys()) - ALLOWED_PLUGIN_KEYS
            if extra:
                errors.append(f"plugin.json has disallowed keys: {sorted(extra)}")
            if manifest.get("name") != "sdlc-studio":
                errors.append(f"plugin.json name must be 'sdlc-studio', got {manifest.get('name')!r}")
            ver = manifest.get("version", "")
            if not isinstance(ver, str) or not SEMVER_RE.match(ver):
                errors.append(f"plugin.json version invalid semver: {ver!r}")
            desc = manifest.get("description", "")
            if not isinstance(desc, str) or not desc.strip():
                errors.append("plugin.json description must be non-empty")

    verifier = plugin_dir / "agents" / "adversarial-verifier.md"
    if not verifier.is_file():
        errors.append(f"Missing subagent file: {verifier}")
    else:
        try:
            vmeta, vbody = split_frontmatter(verifier.read_text(encoding="utf-8"))
            expected_tools = "Read, Grep, Glob, " + ", ".join(
                f"mcp__codebase-memory__{t}" for t in CBM_READONLY_TOOLS
            )
            expected_disallowed = "Write, Edit, MultiEdit, Bash, " + ", ".join(
                f"mcp__codebase-memory__{t}" for t in CBM_MUTATING_TOOLS
            )
            if vmeta.get("tools") != expected_tools:
                errors.append(
                    f"adversarial-verifier.md tools must be {expected_tools!r}, got {vmeta.get('tools')!r}"
                )
            if vmeta.get("disallowedTools") != expected_disallowed:
                errors.append(
                    f"adversarial-verifier.md disallowedTools must be {expected_disallowed!r}, got {vmeta.get('disallowedTools')!r}"
                )
            if vmeta.get("enabledTools") != ["read_file", "grep_search", "find_by_name"]:
                errors.append(f"adversarial-verifier.md enabledTools invalid: {vmeta.get('enabledTools')!r}")
            if vmeta.get("disabledTools") != ["write_file", "edit_file", "run_command"]:
                errors.append(f"adversarial-verifier.md disabledTools invalid: {vmeta.get('disabledTools')!r}")
            for required_phrase in ("EnableWriteTools", "--mode plan", "--permission-mode plan"):
                if required_phrase not in vbody:
                    errors.append(f"adversarial-verifier.md body missing '{required_phrase}'")
        except Exception as exc:
            errors.append(f"adversarial-verifier.md frontmatter error: {exc}")

    skills_dir = plugin_dir / "skills"
    manifest_skills = manifest.get("skills") if isinstance(manifest, dict) else None
    if not isinstance(manifest_skills, list):
        errors.append("plugin.json must declare a 'skills' list")
    for skill in REQUIRED_SKILLS:
        if isinstance(manifest_skills, list) and f"skills/{skill}" not in manifest_skills:
            errors.append(f"plugin.json missing required skill entry: 'skills/{skill}'")
        sfile = skills_dir / skill / "SKILL.md"
        if not sfile.is_file():
            errors.append(f"Missing skill file: {sfile}")
            continue
        raw_text = sfile.read_text(encoding="utf-8")
        max_l = SKILL_MAX_LINES.get(skill)
        if max_l is not None:
            line_count = len(raw_text.splitlines())
            if line_count > max_l:
                errors.append(f"{skill}/SKILL.md exceeds max_lines={max_l} ({line_count} lines)")
        try:
            smeta, _ = split_frontmatter(raw_text)
        except Exception as exc:
            errors.append(f"{skill}/SKILL.md frontmatter error: {exc}")
            continue
        extra_s = set(smeta.keys()) - ALLOWED_SKILL_FRONTMATTER_KEYS
        if extra_s:
            errors.append(f"{skill}/SKILL.md disallowed frontmatter keys: {sorted(extra_s)}")
        sname = smeta.get("name", "")
        if sname != skill or not SKILL_NAME_RE.match(sname) or len(sname) > 64:
            errors.append(f"{skill}/SKILL.md invalid name: {sname!r}")
        sdesc = smeta.get("description", "")
        if not isinstance(sdesc, str) or not sdesc.strip() or len(sdesc) > 1024:
            errors.append(f"{skill}/SKILL.md invalid description")

    if skills_dir.is_dir():
        errors.extend(validate_no_retired_models(sorted(skills_dir.glob("*/SKILL.md"))))
    plugin_cg_targets: list[Path] = [pjson]
    agents_dir = plugin_dir / "agents"
    if agents_dir.is_dir():
        plugin_cg_targets.extend(sorted(agents_dir.glob("*.md")))
    if skills_dir.is_dir():
        plugin_cg_targets.extend(sorted(skills_dir.glob("*/SKILL.md")))
    errors.extend(validate_no_retired_codegraph(plugin_cg_targets))

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    print(f"PASS: skills & plugin schema validation (plugin.json + adversarial-verifier + {len(REQUIRED_SKILLS)} skills)")
    return 0


def validate_no_duplication(
    global_rules: Path,
    plugin_dir: Path,
    rules_dir: Path | None = None,
) -> int:
    if not global_rules.is_file():
        print(f"FAIL: GLOBAL_RULES.md not found: {global_rules}", file=sys.stderr)
        return 1
    global_prose = extract_prose_lines(global_rules.read_text(encoding="utf-8"))
    errors: list[str] = []
    skills_dir = plugin_dir / "skills"
    if not skills_dir.is_dir():
        print(f"FAIL: skills directory not found: {skills_dir}", file=sys.stderr)
        return 1
    for sfile in sorted(skills_dir.glob("*/SKILL.md")):
        s_prose = extract_prose_lines(sfile.read_text(encoding="utf-8"))
        dups = sorted(global_prose & s_prose)
        for d in dups:
            errors.append(f"Duplicate prose (>=50 chars) in {sfile.parent.name}/SKILL.md: {d!r}")
    resolved_rules_dir = rules_dir if rules_dir is not None else (REPO_ROOT / "rules")
    if not resolved_rules_dir.is_dir():
        print(f"FAIL: rules directory not found: {resolved_rules_dir}", file=sys.stderr)
        return 1
    for rfile in sorted(resolved_rules_dir.glob("*.md")):
        r_prose = extract_prose_lines(rfile.read_text(encoding="utf-8"))
        dups = sorted(global_prose & r_prose)
        for d in dups:
            errors.append(f"Duplicate prose (>=50 chars) in rules/{rfile.name}: {d!r}")
    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1
    print("PASS: zero prose duplication (>=50 chars) between GLOBAL_RULES.md, sdlc-studio skills, and rules/*.md")
    return 0


REQUIRED_EVAL_IDS = [
    "reviewer/adversarial-diff-review",
    "reviewer/security-audit",
    "architect/spec-challenge",
]
REQUIRED_EVAL_CASE_KEYS = {"id", "input", "expected_findings", "must_not_miss"}


def validate_evals(evals_dir: Path) -> int:
    errors: list[str] = []
    if not evals_dir.is_dir():
        print(f"FAIL: evals directory not found: {evals_dir}", file=sys.stderr)
        return 1

    for eid in REQUIRED_EVAL_IDS:
        efile = evals_dir / f"{eid}.jsonl"
        if not efile.is_file():
            errors.append(f"Missing required eval golden set: {eid}.jsonl")

    for efile in sorted(evals_dir.rglob("*.jsonl")):
        rel = efile.relative_to(evals_dir).with_suffix("").as_posix()
        raw_lines = [ln for ln in efile.read_text(encoding="utf-8").splitlines() if ln.strip()]
        if len(raw_lines) < 5:
            errors.append(f"{rel}.jsonl must contain at least 5 golden cases (got {len(raw_lines)})")
        seen_ids: set[str] = set()
        for idx, line in enumerate(raw_lines, start=1):
            try:
                obj = json.loads(line)
            except json.JSONDecodeError as exc:
                errors.append(f"{rel}.jsonl:{idx}: invalid JSON ({exc})")
                continue
            if not isinstance(obj, dict):
                errors.append(f"{rel}.jsonl:{idx}: entry must be a JSON object")
                continue
            missing = REQUIRED_EVAL_CASE_KEYS - set(obj.keys())
            if missing:
                errors.append(f"{rel}.jsonl:{idx}: missing keys {sorted(missing)}")
                continue
            cid = obj["id"]
            if not isinstance(cid, str) or not cid.strip():
                errors.append(f"{rel}.jsonl:{idx}: id must be a non-empty string")
            elif cid in seen_ids:
                errors.append(f"{rel}.jsonl:{idx}: duplicate case id '{cid}'")
            else:
                seen_ids.add(cid)
            if not isinstance(obj["input"], str) or not obj["input"].strip():
                errors.append(f"{rel}.jsonl:{idx}: input must be a non-empty string")
            for list_key in ("expected_findings", "must_not_miss"):
                val = obj[list_key]
                if not isinstance(val, list) or not val or not all(isinstance(x, str) and x.strip() for x in val):
                    errors.append(f"{rel}.jsonl:{idx}: {list_key} must be a non-empty list of strings")

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    print(f"PASS: prompt eval golden sets validation ({len(REQUIRED_EVAL_IDS)} required sets)")
    return 0


REQUIRED_PACK_KEYS = {
    "name",
    "version",
    "kind",
    "description",
    "requires",
    "exports",
    "skills",
    "commands",
}
ALLOWED_PACK_KINDS = {"core", "lang", "domain"}


def validate_packs(packs_dir: Path, templates_dir: Path, global_rules: Path) -> int:
    errors: list[str] = []
    if not packs_dir.is_dir():
        print(f"FAIL: packs directory not found: {packs_dir}", file=sys.stderr)
        return 1

    global_prose = extract_prose_lines(global_rules.read_text(encoding="utf-8")) if global_rules.is_file() else set()
    base_template_paths: set[str] = set()
    if templates_dir.is_dir():
        for tf in templates_dir.rglob("*"):
            if tf.is_file():
                base_template_paths.add(tf.relative_to(templates_dir).as_posix())

    manifests: dict[str, dict[str, Any]] = {}
    exported_owners: dict[str, str] = {}
    skill_owners: dict[str, str] = {}
    skill_owners: dict[str, str] = {}

    for pdir in sorted(packs_dir.iterdir()):
        if not pdir.is_dir() or pdir.name.startswith("_"):
            continue
        mfile = pdir / "pack.json"
        if not mfile.is_file():
            errors.append(f"packs/{pdir.name}: missing pack.json")
            continue
        try:
            data = json.loads(mfile.read_text(encoding="utf-8"))
        except Exception as exc:
            errors.append(f"packs/{pdir.name}/pack.json: invalid JSON ({exc})")
            continue
        if not isinstance(data, dict):
            errors.append(f"packs/{pdir.name}/pack.json: must be a JSON object")
            continue
        missing = REQUIRED_PACK_KEYS - set(data.keys())
        if missing:
            errors.append(f"packs/{pdir.name}/pack.json: missing required keys {sorted(missing)}")
            continue
        pname = data["name"]
        if pname != pdir.name:
            errors.append(f"packs/{pdir.name}/pack.json: name '{pname}' != directory '{pdir.name}'")
        if not isinstance(data["version"], str) or not SEMVER_RE.match(data["version"]):
            errors.append(f"packs/{pname}/pack.json: invalid SemVer '{data['version']}'")
        if data["kind"] not in ALLOWED_PACK_KINDS:
            errors.append(f"packs/{pname}/pack.json: invalid kind '{data['kind']}'")
        if not isinstance(data["description"], str) or not data["description"].strip():
            errors.append(f"packs/{pname}/pack.json: description must be non-empty")
        if not isinstance(data["requires"], list) or not all(isinstance(r, str) for r in data["requires"]):
            errors.append(f"packs/{pname}/pack.json: requires must be a list of strings")
        if not isinstance(data["exports"], list) or not all(isinstance(e, str) for e in data["exports"]):
            errors.append(f"packs/{pname}/pack.json: exports must be a list of strings")
        if not isinstance(data["skills"], list) or not all(isinstance(s, str) for s in data["skills"]):
            errors.append(f"packs/{pname}/pack.json: skills must be a list of strings")
        if not isinstance(data["commands"], dict):
            errors.append(f"packs/{pname}/pack.json: commands must be a JSON object")

        manifests[pname] = data

        # Validate exports exist and do not collide with other packs or base templates/
        files_root = pdir / "files"
        for exp in data.get("exports", []):
            norm_exp = exp.lstrip("/")
            if ".." in Path(norm_exp).parts:
                errors.append(f"packs/{pname}: export path contains '..': {exp}")
                continue
            src = files_root / norm_exp
            if not src.is_file():
                errors.append(f"packs/{pname}: declared export missing on disk: files/{norm_exp}")
            if norm_exp in base_template_paths:
                errors.append(f"packs/{pname}: export '{norm_exp}' collides with base templates/")
            elif norm_exp in exported_owners:
                errors.append(
                    f"packs/{pname}: export '{norm_exp}' collides with pack '{exported_owners[norm_exp]}'"
                )
            else:
                exported_owners[norm_exp] = pname
            if src.is_file() and src.suffix.lower() == ".md":
                dups = sorted(global_prose & extract_prose_lines(src.read_text(encoding="utf-8")))
                for d in dups:
                    errors.append(f"packs/{pname}/files/{norm_exp}: duplicate prose vs GLOBAL_RULES.md: {d!r}")

        # Validate pack-scoped skills (<= 40 lines, valid name & frontmatter, zero collisions/duplication)
        for sname in data.get("skills", []):
            if not SKILL_NAME_RE.match(sname) or len(sname) > 64:
                errors.append(f"packs/{pname}: invalid pack skill name '{sname}'")
                continue
            if sname in skill_owners:
                errors.append(f"packs/{pname}: skill '{sname}' collides with pack '{skill_owners[sname]}'")
            else:
                skill_owners[sname] = pname
            sfile = pdir / "skills" / sname / "SKILL.md"
            if not sfile.is_file():
                errors.append(f"packs/{pname}: declared skill missing: skills/{sname}/SKILL.md")
                continue
            raw_s = sfile.read_text(encoding="utf-8")
            if len(raw_s.splitlines()) > 40:
                errors.append(f"packs/{pname}/skills/{sname}/SKILL.md exceeds 40 lines ({len(raw_s.splitlines())})")
            try:
                smeta, _ = split_frontmatter(raw_s)
                if smeta.get("name") != sname:
                    errors.append(f"packs/{pname}/skills/{sname}/SKILL.md: name '{smeta.get('name')}' != '{sname}'")
            except Exception as exc:
                errors.append(f"packs/{pname}/skills/{sname}/SKILL.md: {exc}")
            dups = sorted(global_prose & extract_prose_lines(raw_s))
            for d in dups:
                errors.append(f"packs/{pname}/skills/{sname}/SKILL.md: duplicate prose vs GLOBAL_RULES.md: {d!r}")

    if "core" not in manifests:
        errors.append("packs/core/pack.json is required")

    # Verify requires references exist & graph is acyclic (DFS 3-color)
    for pname, data in manifests.items():
        for req in data.get("requires", []):
            if req not in manifests:
                errors.append(f"packs/{pname}: requires unknown pack '{req}'")

    color: dict[str, int] = {}

    def dfs(node: str) -> None:
        color[node] = 1
        for nxt in manifests.get(node, {}).get("requires", []):
            if nxt not in manifests:
                continue
            if color.get(nxt) == 1:
                errors.append(f"requires cycle detected involving '{node}' -> '{nxt}'")
            elif color.get(nxt, 0) == 0:
                dfs(nxt)
        color[node] = 2

    for pname in sorted(manifests):
        if color.get(pname, 0) == 0:
            dfs(pname)

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    print(f"PASS: packs schema validation ({len(manifests)} pack(s), 0 cycles, 0 collisions)")
    return 0


REQUIRED_ROLES = {
    "product",
    "architect",
    "ux",
    "builder",
    "reviewer",
    "qa",
    "devops",
    "sre",
    "dba",
    "tech-writer",
    "release-manager",
}
STRICT_PLAN_ROLES = {"reviewer", "architect", "ux", "product"}
ALLOWED_ROLE_MODES = {"plan", "edit"}
ALLOWED_ROLE_NETWORKS = {"none", "allowlist", "full"}
REQUIRED_ROUTING_AGENTS = {"gemini", "claude"}
REQUIRED_ROUTING_TIERS = {"1", "2", "3"}
REQUIRED_ROLE_CLASSES = {"builder", "verifier", "orchestrator"}
ALLOWED_ROLE_CLASS_MAP_VALUES = {"builder", "verifier"}
ALLOWED_ROUTING_EFFORTS = {"low", "medium", "high", "xhigh", "max"}
PROMPT_ID_PATTERN = re.compile(r"[a-z0-9-]+/[a-z0-9-]+")
CONTEXT_BUDGET_INT_KEYS = (
    "max_global_rule_bytes",
    "max_global_skills_warn",
    "max_global_mcps_warn",
    "max_skill_lines",
    "max_skill_bytes",
    "max_sdlc_skills_total_bytes",
    "max_global_mcps_fail",
)


VERDICT_SCHEMAS = tuple(
    f"review-verdict-{kind}.schema.json" for kind in ("challenge", "audit", "specialist", "adjudication")
)
SCHEMA_KEYWORDS = {  # the only keywords both reviewer CLIs are known to honor (Spec 026 A1)
    "object": {"type", "properties", "required", "additionalProperties"},
    "array": {"type", "items"},
    "string": {"type", "enum"},
}


def check_schema_node(node: Any, path: str) -> list[str]:
    kind = node.get("type") if isinstance(node, dict) else None
    if not isinstance(kind, str) or kind not in SCHEMA_KEYWORDS:
        return [f"{path}: must be an object with type object, array or string"]
    errors = [f"{path}: unsupported keyword {key!r}" for key in sorted(set(node) - SCHEMA_KEYWORDS[kind])]
    if kind == "array":
        errors += check_schema_node(node.get("items"), f"{path}.items")
    elif kind == "string" and "enum" in node:
        values = node["enum"]
        if not isinstance(values, list) or not values or not all(isinstance(value, str) for value in values):
            errors.append(f"{path}: enum must be a non-empty list of strings")
    elif kind == "object":
        properties = node.get("properties")
        if not isinstance(properties, dict) or not properties:
            return [*errors, f"{path}: properties must be a non-empty object"]
        if node.get("additionalProperties") is not False:
            errors.append(f"{path}: additionalProperties must be false")
        required = node.get("required")
        if not isinstance(required, list) or sorted(map(str, required)) != sorted(properties):
            errors.append(f"{path}: every property must be listed once in required")
        for name, child in properties.items():
            errors += check_schema_node(child, f"{path}.properties.{name}")
    return errors


def validate_verdict_schemas(policies_dir: Path) -> list[str]:
    errors: list[str] = []
    for name in VERDICT_SCHEMAS:
        try:
            data = json.loads((policies_dir / name).read_text(encoding="utf-8"))
        except (OSError, ValueError) as exc:
            errors.append(f"{name}: cannot be read as JSON ({exc})")
            continue
        found = check_schema_node(data, "$")
        if not found and data["type"] != "object":
            found = ["$: the root must have type object"]
        errors += [f"{name}: {error}" for error in found]
    return errors


def validate_specialists(policies_dir: Path, prompts_dir: Path) -> list[str]:
    """Apply the rules of specialists.py, and check that each prompt has a file."""
    name = specialists.POLICY.name
    try:
        data = json.loads((policies_dir / name).read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        return [f"{name}: cannot be read as JSON ({exc})"]
    errors = specialists.policy_errors(data) or [
        f"specialists[{index}].prompt has no file prompts/{entry['prompt']}.md"
        for index, entry in enumerate(data["specialists"])
        if not (prompts_dir / f"{entry['prompt']}.md").is_file()
    ]
    return [f"{name}: {error}" for error in errors]


def route_entry_errors(
    where: str, agent: str, entry: Any, known: dict[str, set[str]], retired_lower: dict[str, set[str]]
) -> list[str]:
    """Check one {model, effort} entry of routes or prompt_routes in model-routing.json."""
    label = f"model-routing.json: {where}"
    if not isinstance(entry, dict):
        return [f"{label} must be a JSON object"]
    errors: list[str] = []
    extra = set(entry) - {"model", "effort"}
    if extra:
        errors.append(f"{label} has unknown keys {sorted(extra)}")
    model = entry.get("model")
    if not isinstance(model, str) or not model.strip():
        errors.append(f"{label}.model must be a non-empty string (got {model!r})")
    else:
        if model.lower() in retired_lower.get(agent, set()):
            errors.append(f"{label}.model '{model}' is in retired_models")
        if agent in known and model not in known[agent]:
            errors.append(f"{label}.model '{model}' not in agents.{agent}.known_models")
    if "effort" not in entry:
        errors.append(f"{label} missing 'effort' key")
        return errors
    effort = entry["effort"]
    if agent == "gemini":
        if effort is not None:
            errors.append(f"{label}.effort must be null (got {effort!r})")
    elif effort is not None and (not isinstance(effort, str) or effort not in ALLOWED_ROUTING_EFFORTS):
        errors.append(f"{label}.effort invalid: {effort!r}")
    return errors


def prompt_route_errors(
    prompt_routes: Any, prompts_dir: Path, known: dict[str, set[str]], retired_lower: dict[str, set[str]]
) -> list[str]:
    """Check the optional prompt_routes object: prompt ID, then tier, then agent; tiers and agents may be left out."""
    root = "model-routing.json: prompt_routes"
    if not isinstance(prompt_routes, dict) or not prompt_routes:
        return [f"{root} must be a non-empty JSON object"]
    errors: list[str] = []
    for pid, tiers in sorted(prompt_routes.items()):
        if not PROMPT_ID_PATTERN.fullmatch(pid) or not (prompts_dir / f"{pid}.md").is_file():
            errors.append(f"{root}['{pid}'] has no prompts/{pid}.md")
        if not isinstance(tiers, dict) or not tiers:
            errors.append(f"{root}['{pid}'] must be a non-empty JSON object")
            continue
        unknown_tiers = set(tiers) - REQUIRED_ROUTING_TIERS
        if unknown_tiers:
            errors.append(f"{root}['{pid}'] unknown tiers {sorted(unknown_tiers)}")
        for tier in sorted(REQUIRED_ROUTING_TIERS & set(tiers)):
            agents = tiers[tier]
            if not isinstance(agents, dict) or not agents:
                errors.append(f"{root}['{pid}']['{tier}'] must be a non-empty JSON object")
                continue
            unknown_agents = set(agents) - REQUIRED_ROUTING_AGENTS
            if unknown_agents:
                errors.append(f"{root}['{pid}']['{tier}'] unknown agents {sorted(unknown_agents)}")
            for agent in sorted(REQUIRED_ROUTING_AGENTS & set(agents)):
                where = f"prompt_routes['{pid}']['{tier}']['{agent}']"
                errors.extend(route_entry_errors(where, agent, agents[agent], known, retired_lower))
    return errors


def validate_policies(policies_dir: Path, prompts_dir: Path) -> int:
    errors: list[str] = []
    if not policies_dir.is_dir():
        print(f"FAIL: policies directory not found: {policies_dir}", file=sys.stderr)
        return 1

    rp_file = policies_dir / "role-permissions.json"
    if not rp_file.is_file():
        errors.append(f"Missing policy file: {rp_file}")
    else:
        try:
            data = json.loads(rp_file.read_text(encoding="utf-8"))
        except Exception as exc:
            errors.append(f"role-permissions.json: invalid JSON ({exc})")
            data = None
        if isinstance(data, dict):
            sv = data.get("schema_version")
            if isinstance(sv, bool) or sv != 1:
                errors.append(f"role-permissions.json: schema_version must be 1 (got {sv!r})")
            roles = data.get("roles")
            if not isinstance(roles, dict):
                errors.append("role-permissions.json: 'roles' must be a JSON object")
            else:
                missing_r = REQUIRED_ROLES - set(roles.keys())
                extra_r = set(roles.keys()) - REQUIRED_ROLES
                if missing_r:
                    errors.append(f"role-permissions.json: missing roles {sorted(missing_r)}")
                if extra_r:
                    errors.append(f"role-permissions.json: unknown roles {sorted(extra_r)}")
                for rname, cfg in sorted(roles.items()):
                    if not isinstance(cfg, dict):
                        errors.append(f"role-permissions.json: role '{rname}' must be an object")
                        continue
                    mode = cfg.get("mode")
                    if mode not in ALLOWED_ROLE_MODES:
                        errors.append(f"role-permissions.json: role '{rname}' invalid mode {mode!r}")
                    if rname in STRICT_PLAN_ROLES and mode != "plan":
                        errors.append(f"role-permissions.json: role '{rname}' must have mode 'plan' (got {mode!r})")
                    for bkey in ("fs_write", "shell_mutate", "sandbox_recommended"):
                        if not isinstance(cfg.get(bkey), bool):
                            errors.append(f"role-permissions.json: role '{rname}'.{bkey} must be boolean")
                    if cfg.get("network") not in ALLOWED_ROLE_NETWORKS:
                        errors.append(f"role-permissions.json: role '{rname}'.network invalid: {cfg.get('network')!r}")

    mcp_file = policies_dir / "mcp-allowlist.json"
    if mcp_file.is_file():
        try:
            raw_mcp = mcp_file.read_text(encoding="utf-8")
            mdata = json.loads(raw_mcp)
        except Exception as exc:
            errors.append(f"mcp-allowlist.json: invalid JSON ({exc})")
            mdata = None
            raw_mcp = ""
        if mdata is not None and not isinstance(mdata, dict):
            errors.append("mcp-allowlist.json: root must be a JSON object")
        elif isinstance(mdata, dict):
            if RETIRED_CODEGRAPH_RE.search(raw_mcp):
                errors.append("mcp-allowlist.json: retired 'codegraph' reference is forbidden")
            msv = mdata.get("schema_version")
            if isinstance(msv, bool) or msv != 1:
                errors.append(f"mcp-allowlist.json: schema_version must be 1 (got {msv!r})")

            def _check_str_list(val: Any, field: str, required_item: str) -> None:
                if not isinstance(val, list) or not val:
                    errors.append(f"mcp-allowlist.json: {field} must be a non-empty list of strings")
                    return
                seen: set[str] = set()
                for item in val:
                    if not isinstance(item, str) or not item.strip():
                        errors.append(f"mcp-allowlist.json: {field} contains empty or non-string entry {item!r}")
                        continue
                    if item in seen:
                        errors.append(f"mcp-allowlist.json: {field} contains duplicate entry '{item}'")
                    else:
                        seen.add(item)
                if required_item not in seen:
                    errors.append(f"mcp-allowlist.json: {field} missing required entry '{required_item}'")

            agents = mdata.get("agents")
            if not isinstance(agents, dict) or not {"antigravity", "claude"}.issubset(set(agents.keys())):
                errors.append("mcp-allowlist.json: must define agents.antigravity and agents.claude")
            else:
                _check_str_list(agents.get("antigravity"), "agents.antigravity", "codebase-memory")
                _check_str_list(agents.get("claude"), "agents.claude", "codebase-memory")
            _check_str_list(mdata.get("known_local_clis"), "known_local_clis", "codebase-memory-mcp")

    cb_file = policies_dir / "context-budgets.json"
    if cb_file.is_file():
        try:
            cdata = json.loads(cb_file.read_text(encoding="utf-8"))
            if not isinstance(cdata, dict):
                errors.append("context-budgets.json: root must be a JSON object")
            else:
                csv = cdata.get("schema_version")
                if isinstance(csv, bool) or csv != 1:
                    errors.append(f"context-budgets.json: schema_version must be 1 (got {csv!r})")
                for k in CONTEXT_BUDGET_INT_KEYS:
                    val = cdata.get(k)
                    if isinstance(val, bool) or not isinstance(val, int) or val <= 0:
                        errors.append(f"context-budgets.json: '{k}' must be a positive integer (got {val!r})")
                mcps_warn = cdata.get("max_global_mcps_warn")
                mcps_fail = cdata.get("max_global_mcps_fail")
                if (
                    not isinstance(mcps_warn, bool)
                    and isinstance(mcps_warn, int)
                    and mcps_warn > 0
                    and not isinstance(mcps_fail, bool)
                    and isinstance(mcps_fail, int)
                    and mcps_fail > 0
                    and mcps_fail < mcps_warn
                ):
                    errors.append(
                        f"context-budgets.json: 'max_global_mcps_fail' ({mcps_fail}) must be >= 'max_global_mcps_warn' ({mcps_warn})"
                    )
        except Exception as exc:
            errors.append(f"context-budgets.json: invalid JSON ({exc})")

    mr_file = policies_dir / "model-routing.json"
    if not mr_file.is_file():
        errors.append(f"model-routing.json: missing required policy file ({mr_file})")
    else:
        try:
            mrdata = json.loads(mr_file.read_text(encoding="utf-8"))
        except Exception as exc:
            errors.append(f"model-routing.json: invalid JSON ({exc})")
            mrdata = None
        if mrdata is not None and not isinstance(mrdata, dict):
            errors.append("model-routing.json: root must be a JSON object")
        elif isinstance(mrdata, dict):
            msv = mrdata.get("schema_version")
            if isinstance(msv, bool) or msv != 1:
                errors.append(f"model-routing.json: schema_version must be 1 (got {msv!r})")

            known_by_agent: dict[str, set[str]] = {}
            retired_by_agent_lower: dict[str, set[str]] = {}
            mr_agents = mrdata.get("agents")
            if not isinstance(mr_agents, dict):
                errors.append("model-routing.json: 'agents' must be a JSON object")
            else:
                missing_a = REQUIRED_ROUTING_AGENTS - set(mr_agents.keys())
                extra_a = set(mr_agents.keys()) - REQUIRED_ROUTING_AGENTS
                if missing_a:
                    errors.append(f"model-routing.json: missing agents {sorted(missing_a)}")
                if extra_a:
                    errors.append(f"model-routing.json: unknown agents {sorted(extra_a)}")
                for aname in sorted(REQUIRED_ROUTING_AGENTS & set(mr_agents.keys())):
                    acfg = mr_agents[aname]
                    if not isinstance(acfg, dict):
                        errors.append(f"model-routing.json: agents.{aname} must be a JSON object")
                        continue
                    km = acfg.get("known_models")
                    if (
                        not isinstance(km, list)
                        or not km
                        or not all(isinstance(x, str) and x.strip() for x in km)
                    ):
                        errors.append(
                            f"model-routing.json: agents.{aname}.known_models must be a non-empty list of non-empty strings"
                        )
                    else:
                        known_by_agent[aname] = set(km)
                    rm = acfg.get("retired_models")
                    if not isinstance(rm, list) or not all(isinstance(x, str) and x.strip() for x in rm):
                        errors.append(
                            f"model-routing.json: agents.{aname}.retired_models must be a list of non-empty strings"
                        )
                    else:
                        retired_by_agent_lower[aname] = {x.lower() for x in rm}
                    if aname in known_by_agent and aname in retired_by_agent_lower:
                        overlap = sorted(
                            m for m in known_by_agent[aname] if m.lower() in retired_by_agent_lower[aname]
                        )
                        if overlap:
                            errors.append(
                                f"model-routing.json: agents.{aname}.known_models overlaps retired_models: {overlap}"
                            )

            rcm = mrdata.get("role_class_map")
            if not isinstance(rcm, dict):
                errors.append("model-routing.json: 'role_class_map' must be a JSON object")
            else:
                missing_rc = REQUIRED_ROLES - set(rcm.keys())
                extra_rc = set(rcm.keys()) - REQUIRED_ROLES
                if missing_rc:
                    errors.append(f"model-routing.json: role_class_map missing roles {sorted(missing_rc)}")
                if extra_rc:
                    errors.append(f"model-routing.json: role_class_map unknown roles {sorted(extra_rc)}")
                for rname, rclass in sorted(rcm.items()):
                    if not isinstance(rclass, str) or rclass not in ALLOWED_ROLE_CLASS_MAP_VALUES:
                        errors.append(
                            f"model-routing.json: role_class_map['{rname}'] must be in {sorted(ALLOWED_ROLE_CLASS_MAP_VALUES)} (got {rclass!r})"
                        )

            routes = mrdata.get("routes")
            if not isinstance(routes, dict):
                errors.append("model-routing.json: 'routes' must be a JSON object")
            else:
                missing_t = REQUIRED_ROUTING_TIERS - set(routes.keys())
                extra_t = set(routes.keys()) - REQUIRED_ROUTING_TIERS
                if missing_t:
                    errors.append(f"model-routing.json: routes missing tiers {sorted(missing_t)}")
                if extra_t:
                    errors.append(f"model-routing.json: routes unknown tiers {sorted(extra_t)}")
                for tier in sorted(REQUIRED_ROUTING_TIERS & set(routes.keys())):
                    tcfg = routes[tier]
                    if not isinstance(tcfg, dict):
                        errors.append(f"model-routing.json: routes['{tier}'] must be a JSON object")
                        continue
                    missing_cls = REQUIRED_ROLE_CLASSES - set(tcfg.keys())
                    extra_cls = set(tcfg.keys()) - REQUIRED_ROLE_CLASSES
                    if missing_cls:
                        errors.append(
                            f"model-routing.json: routes['{tier}'] missing role classes {sorted(missing_cls)}"
                        )
                    if extra_cls:
                        errors.append(
                            f"model-routing.json: routes['{tier}'] unknown role classes {sorted(extra_cls)}"
                        )
                    for rclass in sorted(REQUIRED_ROLE_CLASSES & set(tcfg.keys())):
                        ccfg = tcfg[rclass]
                        if not isinstance(ccfg, dict):
                            errors.append(
                                f"model-routing.json: routes['{tier}']['{rclass}'] must be a JSON object"
                            )
                            continue
                        missing_ra = REQUIRED_ROUTING_AGENTS - set(ccfg.keys())
                        extra_ra = set(ccfg.keys()) - REQUIRED_ROUTING_AGENTS
                        if missing_ra:
                            errors.append(
                                f"model-routing.json: routes['{tier}']['{rclass}'] missing agents {sorted(missing_ra)}"
                            )
                        if extra_ra:
                            errors.append(
                                f"model-routing.json: routes['{tier}']['{rclass}'] unknown agents {sorted(extra_ra)}"
                            )
                        for aname in sorted(REQUIRED_ROUTING_AGENTS & set(ccfg.keys())):
                            errors.extend(
                                route_entry_errors(
                                    f"routes['{tier}']['{rclass}']['{aname}']",
                                    aname, ccfg[aname], known_by_agent, retired_by_agent_lower,
                                )
                            )

            if "prompt_routes" in mrdata:
                errors.extend(
                    prompt_route_errors(mrdata["prompt_routes"], prompts_dir, known_by_agent, retired_by_agent_lower)
                )

    for fname, check in (
        (tool_compat.CONTRACTS_FILE, tool_compat.contract_errors),
        (tool_compat.OWNERSHIP_FILE, tool_compat.ownership_errors),
    ):
        _, found = tool_compat.load_policy(policies_dir / fname, REPO_ROOT, check)
        errors.extend(f"{fname}: {err}" for err in found)

    errors.extend(validate_verdict_schemas(policies_dir))
    errors.extend(validate_specialists(policies_dir, prompts_dir))
    errors.extend(validate_no_retired_codegraph(sorted(policies_dir.glob("*.json"))))

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    extras = ["model-routing.json", specialists.POLICY.name, tool_compat.CONTRACTS_FILE, tool_compat.OWNERSHIP_FILE]
    if mcp_file.is_file():
        extras.append("mcp-allowlist.json")
    if cb_file.is_file():
        extras.append("context-budgets.json")
    suffix = " + " + " + ".join(extras) if extras else ""
    print(f"PASS: policies schema validation (role-permissions.json{suffix})")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate AI-Workflow v3.0 schemas.")
    parser.add_argument("--prompts", action="store_true", help="Validate prompts/ files")
    parser.add_argument("--prompts-dir", type=Path, default=None, help="Override prompts directory")
    parser.add_argument("--plugin-dir", type=Path, default=None, help="Override sdlc-studio plugin directory")
    parser.add_argument("--evals", action="store_true", help="Validate evals/prompts/ JSONL golden sets")
    parser.add_argument("--packs", action="store_true", help="Validate packs/*/pack.json manifests")
    parser.add_argument("--policies", action="store_true", help="Validate policies/*.json files")
    parser.add_argument("--skills", action="store_true", help="Validate sdlc-studio plugin & skills (T4)")
    parser.add_argument("--no-duplication", action="store_true", help="Check zero prose duplication (T4)")
    args = parser.parse_args()

    run_all = not args.prompts and not args.skills and not args.no_duplication and not args.evals and not args.packs and not args.policies
    plugin_dir = args.plugin_dir or Path(
        os.environ.get("AI_WORKFLOW_PLUGIN_DIR", str(REPO_ROOT / "plugins" / "sdlc-studio"))
    )
    prompts_dir = args.prompts_dir or Path(
        os.environ.get("AI_WORKFLOW_PROMPTS_DIR", str(REPO_ROOT / "prompts"))
    )
    rc = 0
    if run_all or args.prompts:
        rc = max(rc, validate_prompts(prompts_dir))
    if run_all or args.skills:
        rc = max(rc, validate_skills(plugin_dir))
    rules_dir = Path(os.environ.get("AI_WORKFLOW_RULES_DIR") or str(REPO_ROOT / "rules"))
    if run_all:
        active_docs: list[Path] = [REPO_ROOT / "GLOBAL_RULES.md", REPO_ROOT / "GLOSSARY.md"]
        if rules_dir.is_dir():
            active_docs.extend(sorted(rules_dir.glob("*.md")))
        retired_doc_errors = validate_no_retired_models(active_docs)
        if retired_doc_errors:
            for err in retired_doc_errors:
                print(f"FAIL: {err}", file=sys.stderr)
            rc = 1
        else:
            print(f"PASS: zero retired model references in active docs ({len(active_docs)} files)")
        retired_cg_errors = validate_no_retired_codegraph(active_docs)
        if retired_cg_errors:
            for err in retired_cg_errors:
                print(f"FAIL: {err}", file=sys.stderr)
            rc = 1
        else:
            print(f"PASS: zero retired codegraph references in active docs ({len(active_docs)} files)")
    if run_all or args.no_duplication:
        rc = max(rc, validate_no_duplication(REPO_ROOT / "GLOBAL_RULES.md", plugin_dir, rules_dir))
    if run_all or args.evals:
        evals_dir = Path(os.environ.get("AI_WORKFLOW_EVALS_DIR", str(REPO_ROOT / "evals" / "prompts")))
        rc = max(rc, validate_evals(evals_dir))
    if run_all or args.packs:
        packs_dir = Path(os.environ.get("AI_WORKFLOW_PACKS_DIR", str(REPO_ROOT / "packs")))
        rc = max(rc, validate_packs(packs_dir, REPO_ROOT / "templates", REPO_ROOT / "GLOBAL_RULES.md"))
    if run_all or args.policies:
        policies_dir = Path(os.environ.get("AI_WORKFLOW_POLICIES_DIR", str(REPO_ROOT / "policies")))
        rc = max(rc, validate_policies(policies_dir, prompts_dir))
    return rc


if __name__ == "__main__":
    raise SystemExit(main())
