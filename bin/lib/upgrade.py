#!/usr/bin/env python3
"""Non-destructive SemVer project upgrader for AI-Workflow (ai-workflow upgrade)."""

from __future__ import annotations

import hashlib
import os
import re
import shutil
import sys
import tempfile
from pathlib import Path
from typing import Any

import yaml

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))
import detect_mode  # noqa: E402
import detect_packs  # noqa: E402

SEMVER_RE = re.compile(r"^([0-9]+)\.([0-9]+)\.([0-9]+)$")


def parse_semver(ver: str) -> tuple[int, int, int] | None:
    m = SEMVER_RE.fullmatch(ver.strip())
    if not m:
        return None
    return int(m.group(1)), int(m.group(2)), int(m.group(3))


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def check_path_boundary(target_raw: Path, resolved_target: Path, rel_path: str) -> str | None:
    cur = target_raw
    for part in Path(rel_path).parts:
        cur = cur / part
        if cur.is_symlink():
            return f"symlink not allowed in destination path: {rel_path}"
    dest = target_raw / rel_path
    resolved_parent = dest.parent.resolve()
    if resolved_parent != resolved_target and resolved_target not in resolved_parent.parents:
        return f"resolved destination escapes target directory: {rel_path}"
    return None


def main(argv: list[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    target_arg = "."
    dry_run = False
    extra_packs_csv = ""
    pos_set = False

    i = 0
    while i < len(args):
        tok = args[i]
        if tok == "--dry-run":
            dry_run = True
            i += 1
        elif tok == "--packs":
            if i + 1 >= len(args):
                print("USAGE_ERROR: --packs requires a comma-separated list", file=sys.stderr)
                return 2
            extra_packs_csv = args[i + 1]
            i += 2
        elif tok.startswith("--packs="):
            extra_packs_csv = tok.split("=", 1)[1]
            i += 1
        elif tok.startswith("-"):
            print(f"USAGE_ERROR: unknown option '{tok}'", file=sys.stderr)
            return 2
        else:
            if not pos_set:
                target_arg = tok
                pos_set = True
                i += 1
            else:
                print(f"USAGE_ERROR: unexpected argument '{tok}'", file=sys.stderr)
                return 2

    target_str = target_arg.rstrip("/") if target_arg != "/" else "/"
    target_raw = Path(target_str)
    if target_raw.is_symlink():
        print(f"BOUNDARY_VIOLATION: target directory itself is a symlink: {target_raw}", file=sys.stderr)
        return 6
    if not target_raw.is_dir():
        print(f"USAGE_ERROR: target directory does not exist: {target_raw}", file=sys.stderr)
        return 2

    resolved_target = target_raw.resolve()
    default_root = SCRIPT_DIR.parent.parent
    root = Path(os.environ.get("AI_WORKFLOW_ROOT", str(default_root)))
    version_file = root / "VERSION"
    installed_ver = version_file.read_text(encoding="utf-8").strip() if version_file.is_file() else "3.0.0"
    installed_tuple = parse_semver(installed_ver) or (3, 0, 0)

    packs_dir = Path(os.environ.get("AI_WORKFLOW_PACKS_DIR", str(root / "packs")))
    templates_dir = root / "templates"
    available = detect_packs.load_packs(packs_dir)

    manifest_path = target_raw / ".ai-workflow.yml"
    if manifest_path.is_symlink():
        print("BOUNDARY_VIOLATION: symlink not allowed in destination path: .ai-workflow.yml", file=sys.stderr)
        return 6
    if manifest_path.exists() and not manifest_path.is_file():
        print("MANIFEST_INVALID: .ai-workflow.yml exists but is not a regular file", file=sys.stderr)
        return 4

    existing_manifest: dict[str, Any] | None = None
    if manifest_path.is_file():
        try:
            parsed = yaml.safe_load(manifest_path.read_text(encoding="utf-8"))
        except Exception as exc:
            print(f"MANIFEST_INVALID: failed to parse .ai-workflow.yml ({exc})", file=sys.stderr)
            return 4
        if not isinstance(parsed, dict):
            print("MANIFEST_INVALID: .ai-workflow.yml must be a YAML mapping", file=sys.stderr)
            return 4
        proj_ver_raw = parsed.get("workflow_version")
        if not isinstance(proj_ver_raw, str):
            print("MANIFEST_INVALID: missing or invalid workflow_version", file=sys.stderr)
            return 4
        proj_tuple = parse_semver(proj_ver_raw)
        if proj_tuple is None:
            print(f"MANIFEST_INVALID: non-SemVer workflow_version '{proj_ver_raw}'", file=sys.stderr)
            return 4
        if proj_tuple > installed_tuple:
            print(
                f"VERSION_STATE_INVALID: project workflow_version ({proj_ver_raw}) > installed ({installed_ver}); downgrade refused",
                file=sys.stderr,
            )
            return 9
        raw_packs = parsed.get("packs")
        if raw_packs is not None and (not isinstance(raw_packs, list) or not all(isinstance(x, str) for x in raw_packs)):
            print("MANIFEST_INVALID: packs must be a list of strings", file=sys.stderr)
            return 4
        raw_runner = parsed.get("task_runner", "just")
        if raw_runner not in ("just", "make"):
            print(f"MANIFEST_INVALID: invalid task_runner '{raw_runner}'", file=sys.stderr)
            return 4
        raw_ci = parsed.get("ci_provider", "both")
        if raw_ci not in ("both", "github-actions", "gitlab-ci"):
            print(f"MANIFEST_INVALID: invalid ci_provider '{raw_ci}'", file=sys.stderr)
            return 4
        raw_mode = parsed.get("entry_mode")
        if raw_mode is not None and raw_mode not in ("greenfield", "in-progress", "legacy"):
            print(f"MANIFEST_INVALID: invalid entry_mode '{raw_mode}'", file=sys.stderr)
            return 4
        raw_profile = parsed.get("profile")
        if raw_profile is not None and raw_profile not in ("minimal", "standard", "full"):
            print(f"MANIFEST_INVALID: invalid profile '{raw_profile}'", file=sys.stderr)
            return 4

        existing_manifest = parsed
        from_ver = proj_ver_raw
        cur_packs = list(raw_packs) if raw_packs is not None else ["core"]
        entry_mode = str(raw_mode) if raw_mode is not None else detect_mode.detect_mode(resolved_target)["mode"]
        has_explicit_profile = raw_profile is not None
        profile = str(raw_profile) if has_explicit_profile else "full"
        task_runner = str(raw_runner)
        ci_provider = str(raw_ci)
    else:
        from_ver = "2.x-legacy"
        cur_packs = ["core"]
        entry_mode = detect_mode.detect_mode(resolved_target)["mode"]
        has_explicit_profile = False
        profile = "full"
        task_runner = "just"
        ci_provider = "both"

    req_packs = list(cur_packs)
    if extra_packs_csv.strip():
        req_packs.extend([p.strip() for p in extra_packs_csv.split(",") if p.strip()])

    try:
        ordered_packs = detect_packs.resolve_and_order_packs(req_packs, available)
    except KeyError as exc:
        print(f"PACK_NOT_FOUND: unknown pack '{exc.args[0]}'", file=sys.stderr)
        return 3

    # Build expected file map: base templates + active packs (respecting profile, task_runner, ci_provider)
    _, _, traits = detect_packs.detect_stack_packs_and_traits(resolved_target, available)
    planned_files: list[tuple[Path, str]] = []
    seen: set[str] = set()
    if templates_dir.is_dir():
        for src in sorted(templates_dir.rglob("*")):
            if src.is_file() and not src.is_symlink():
                rel = src.relative_to(templates_dir).as_posix()
                if has_explicit_profile:
                    if task_runner == "just" and rel == "Makefile":
                        continue
                    if task_runner == "make" and rel == "justfile":
                        continue
                if profile == "minimal" and (rel == "README.md" or rel.startswith("docs/adr/") or rel.startswith("specs/_template/")):
                    continue
                if profile == "standard" and rel.startswith("specs/_template/"):
                    continue
                seen.add(rel)
                planned_files.append((src, rel))
    for src_str, rel in detect_packs.collect_pack_exports(
        ordered_packs, available, ci_provider=ci_provider, profile=profile, traits=traits
    ):
        if rel not in seen:
            seen.add(rel)
            planned_files.append((Path(src_str), rel))

    # Phase 1: Preflight boundary checks (strictly zero writes)
    for _, rel in planned_files:
        err = check_path_boundary(target_raw, resolved_target, rel)
        if err:
            print(f"BOUNDARY_VIOLATION: {err}", file=sys.stderr)
            return 6

    to_create: list[tuple[Path, str]] = []
    manual_merge: list[str] = []
    for src, rel in planned_files:
        dst = target_raw / rel
        if not dst.exists():
            to_create.append((src, rel))
        elif dst.is_file() and sha256_file(dst) == sha256_file(src):
            continue
        else:
            manual_merge.append(rel)

    new_manifest = dict(existing_manifest) if existing_manifest is not None else {}
    new_manifest.update(
        {
            "workflow_version": installed_ver,
            "entry_mode": entry_mode,
            "packs": ordered_packs,
            "task_runner": task_runner,
            "ci_provider": ci_provider,
        }
    )
    manifest_changed = existing_manifest != new_manifest

    print(f"Upgrade plan for {resolved_target}: {from_ver} -> {installed_ver} (packs: [{','.join(ordered_packs)}])")
    if not to_create and not manifest_changed:
        for rel in manual_merge:
            print(f"  [MANUAL-MERGE] {rel} (customized; preserved)")
        print("STATUS: OK (0 changes)")
        return 0

    for _, rel in to_create:
        print(f"  [CREATE]       {rel}")
    for rel in manual_merge:
        print(f"  [MANUAL-MERGE] {rel} (customized; never overwritten)")
    if manifest_changed:
        tag = "[CREATE]" if existing_manifest is None else "[UPDATE]"
        print(f"  {tag:14s} .ai-workflow.yml ({from_ver} -> {installed_ver})")

    if dry_run:
        print(f"Dry-run summary: {len(to_create)} to create, {len(manual_merge)} manual-merge (0 files written).")
        return 0

    for src, rel in to_create:
        dst = target_raw / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)

    if manifest_changed:
        content = yaml.safe_dump(new_manifest, sort_keys=False)
        fd, tmp_name = tempfile.mkstemp(dir=str(resolved_target), prefix=".ai-wf-upgrade-")
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as fh:
                fh.write(content)
            os.chmod(tmp_name, 0o644)
            os.replace(tmp_name, manifest_path)
        except Exception:
            if os.path.exists(tmp_name):
                os.unlink(tmp_name)
            raise

    print(f"Upgrade complete: {len(to_create)} created, {len(manual_merge)} manual-merge preserved.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
