#!/usr/bin/env python3
"""CI Tier 2/3 spec-approval gate for High-Risk Surfaces (Spec 003 / S3.6)."""

from __future__ import annotations

import fnmatch
import re
import subprocess
import sys
from pathlib import Path


def parse_high_risk_globs(agents_md: Path) -> list[str]:
    if not agents_md.is_file():
        return []
    text = agents_md.read_text(encoding="utf-8", errors="ignore")
    m = re.search(r"##\s+High-Risk Surfaces.*?```globs\s*\n(.*?)```", text, flags=re.DOTALL)
    if not m:
        return []
    return [ln.strip() for ln in m.group(1).splitlines() if ln.strip() and not ln.strip().startswith("#")]


def glob_match(rel_path: str, pattern: str) -> bool:
    rel = rel_path
    while rel.startswith("./"):
        rel = rel[2:]
    if fnmatch.fnmatch(rel, pattern):
        return True
    if pattern.startswith("**/") and fnmatch.fnmatch(rel, pattern[3:]):
        return True
    return False


def has_approved_spec(repo: Path, rel_path: str) -> bool:
    specs_dir = repo / "specs"
    if not specs_dir.is_dir():
        return False
    for spec_file in specs_dir.glob("*/spec.md"):
        txt = spec_file.read_text(encoding="utf-8", errors="ignore")
        if not re.search(r"\*\*Status:\*\*\s*`?Approved`?", txt):
            continue
        surf_m = re.search(r"\*\*Surfaces:\*\*\s*(.+)", txt)
        if not surf_m:
            continue
        globs = [g.strip().strip("`") for g in surf_m.group(1).split(",") if g.strip()]
        if any(glob_match(rel_path, g) for g in globs):
            return True
    return False


def main(argv: list[str]) -> int:
    base = "main"
    head = "HEAD"
    repo = Path.cwd()
    i = 0
    while i < len(argv):
        if argv[i] == "--base" and i + 1 < len(argv):
            base = argv[i + 1]; i += 2
        elif argv[i] == "--head" and i + 1 < len(argv):
            head = argv[i + 1]; i += 2
        elif argv[i] == "--repo" and i + 1 < len(argv):
            repo = Path(argv[i + 1]).resolve(); i += 2
        else:
            print(f"Usage: ci-spec-gate.py --base <ref> --head <ref> [--repo <dir>]", file=sys.stderr)
            return 2

    globs = parse_high_risk_globs(repo / "AGENTS.md")
    if not globs:
        print("PASS: no High-Risk Surfaces globs declared in AGENTS.md")
        return 0

    diff = subprocess.run(
        ["git", "-C", str(repo), "diff", "--name-only", f"{base}...{head}"],
        capture_output=True,
        text=True,
        check=True,
    )
    uncovered: list[str] = []
    for path in [ln.strip() for ln in diff.stdout.splitlines() if ln.strip()]:
        if any(glob_match(path, g) for g in globs):
            if not has_approved_spec(repo, path):
                uncovered.append(path)

    if uncovered:
        print(f"CI_SPEC_GATE_FAILED: High-Risk paths without matching Status: Approved spec: {', '.join(uncovered)}", file=sys.stderr)
        return 1
    print("PASS: all modified High-Risk Surfaces covered by Status: Approved spec(s)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
