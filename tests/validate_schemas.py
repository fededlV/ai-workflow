#!/usr/bin/env python3
"""Schema validator for AI-Workflow v2.5 prompts, skills, and anti-duplication."""

from __future__ import annotations

import argparse
import os
import re
import sys
from pathlib import Path
from typing import Any

import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent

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

    for pfile in sorted(prompts_dir.rglob("*.md")):
        if pfile.name == "README.md":
            continue
        errors.extend(validate_prompt_file(pfile, prompts_dir))

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    print(f"PASS: prompts schema validation ({len(REQUIRED_PROMPT_IDS)} required prompts + README.md)")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate AI-Workflow v2.5 schemas.")
    parser.add_argument("--prompts", action="store_true", help="Validate prompts/ files")
    parser.add_argument("--prompts-dir", type=Path, default=None, help="Override prompts directory")
    parser.add_argument("--skills", action="store_true", help="Validate sdlc-studio plugin & skills (T4)")
    parser.add_argument("--no-duplication", action="store_true", help="Check zero prose duplication (T4)")
    args = parser.parse_args()

    run_prompts = args.prompts or (not args.skills and not args.no_duplication)
    rc = 0
    if run_prompts:
        prompts_dir = args.prompts_dir or Path(
            os.environ.get("AI_WORKFLOW_PROMPTS_DIR", str(REPO_ROOT / "prompts"))
        )
        rc = max(rc, validate_prompts(prompts_dir))
    return rc


if __name__ == "__main__":
    raise SystemExit(main())
