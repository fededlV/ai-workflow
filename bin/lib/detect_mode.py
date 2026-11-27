#!/usr/bin/env python3
"""Deterministic repository entry-mode detector (greenfield | in-progress | legacy)."""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import stat
import subprocess
import sys
from pathlib import Path

RELEASE_TAG_RE = re.compile(r"^v?[0-9]+\.[0-9]+")
CI_DEPLOY_RE = re.compile(r"(?im)^\s*(deploy\s*:|stage\s*:\s*deploy\b|deployment\b)")

DEPLOY_FILES = (
    "Dockerfile",
    "docker-compose.yml",
    "docker-compose.yaml",
    "compose.yml",
    "compose.yaml",
    "netlify.toml",
    "vercel.json",
    "fly.toml",
)
DEPLOY_DIRS = ("k8s", "helm", "terraform")
SOURCE_DIRS = ("src", "app", "cmd", "lib", "pkg", "internal", "packages")
SOURCE_EXTS = {".py", ".ts", ".tsx", ".js", ".jsx", ".go", ".rs", ".java"}


def _run_git(target: Path, args: list[str]) -> tuple[int, str]:
    clean_env = {
        k: v
        for k, v in os.environ.items()
        if k not in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR")
    }
    try:
        res = subprocess.run(
            ["git", "-C", str(target), *args],
            capture_output=True,
            text=True,
            timeout=2,
            env=clean_env,
            check=False,
        )
        return res.returncode, res.stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return 127, ""


def _has_source_files(target: Path) -> list[str]:
    found: list[str] = []
    # Top-level source files
    try:
        for entry in sorted(target.iterdir()):
            if entry.is_file() and entry.suffix.lower() in SOURCE_EXTS:
                found.append(f"source_file:{entry.name}")
                break
    except OSError:
        pass
    if found:
        return found

    # Standard source directories (bounded depth to stay fast)
    for sdir_name in SOURCE_DIRS:
        sdir = target / sdir_name
        if not sdir.is_dir() or sdir.is_symlink():
            continue
        for root, dirs, files in os.walk(sdir, followlinks=False):
            dirs[:] = [d for d in dirs if not d.startswith(".") and d not in ("node_modules", "__pycache__", "venv", ".venv")]
            for fname in files:
                if Path(fname).suffix.lower() in SOURCE_EXTS:
                    rel = Path(root, fname).relative_to(target).as_posix()
                    found.append(f"source_file:{rel}")
                    return found
            # Limit walk depth to 4 levels
            rel_depth = len(Path(root).relative_to(sdir).parts)
            if rel_depth >= 4:
                dirs[:] = []
    return found


def _detect_deploy_manifests(target: Path) -> list[str]:
    signals: list[str] = []
    for fname in DEPLOY_FILES:
        if (target / fname).is_file():
            signals.append(f"deploy_manifest:{fname}")
    for dname in DEPLOY_DIRS:
        if (target / dname).is_dir():
            signals.append(f"deploy_dir:{dname}/")
    try:
        for entry in sorted(target.iterdir()):
            if entry.is_file() and entry.suffix.lower() == ".tf":
                signals.append(f"deploy_manifest:{entry.name}")
                break
    except OSError:
        pass

    # Check CI workflows for deploy/release jobs
    ci_candidates: list[Path] = []
    gh_wf = target / ".github" / "workflows"
    if gh_wf.is_dir() and not gh_wf.is_symlink():
        for ext in ("*.yml", "*.yaml"):
            ci_candidates.extend(sorted(gh_wf.glob(ext)))
    gl_ci = target / ".gitlab-ci.yml"
    if gl_ci.is_file():
        ci_candidates.append(gl_ci)

    for ci_file in ci_candidates:
        try:
            if ci_file.is_symlink():
                continue
            st = os.lstat(ci_file)
            if not stat.S_ISREG(st.st_mode):
                continue
            with open(ci_file, "rb") as fh:
                text = fh.read(65536).decode("utf-8", errors="ignore")
        except OSError:
            continue
        if CI_DEPLOY_RE.search(text):
            rel = ci_file.relative_to(target).as_posix()
            signals.append(f"ci_deploy:{rel}")
            break
    return signals


def detect_mode(target_path: Path) -> dict:
    resolved = target_path.resolve()
    warnings: list[str] = []
    legacy_signals: list[str] = []
    in_progress_signals: list[str] = []

    use_git = False
    if shutil.which("git") is None:
        warnings.append("git_unavailable")
    else:
        rc, toplevel = _run_git(resolved, ["rev-parse", "--show-toplevel"])
        if rc != 0 or not toplevel:
            warnings.append("no_git_repo")
        elif Path(toplevel).resolve() != resolved:
            warnings.append("nested_git_subdir")
        else:
            use_git = True
            if (resolved / ".git" / "shallow").is_file():
                warnings.append("shallow_clone")

    if use_git:
        rc_t, tags_out = _run_git(resolved, ["tag", "-l"])
        if rc_t == 0 and tags_out:
            for tag in tags_out.splitlines():
                t = tag.strip()
                if RELEASE_TAG_RE.match(t):
                    legacy_signals.append(f"git_tag:{t}")
                    break

        rc_c, count_out = _run_git(resolved, ["rev-list", "--count", "HEAD"])
        if rc_c == 0 and count_out.isdigit():
            commit_count = int(count_out)
            if commit_count > 3:
                in_progress_signals.append(f"git_commits:{commit_count}")

    legacy_signals.extend(_detect_deploy_manifests(resolved))
    in_progress_signals.extend(_has_source_files(resolved))

    if legacy_signals:
        mode = "legacy"
        signals = legacy_signals
    elif in_progress_signals:
        mode = "in-progress"
        signals = in_progress_signals
    else:
        mode = "greenfield"
        signals = ["no_source_or_deploy_signals"]

    return {
        "mode": mode,
        "target": str(resolved),
        "signals": signals,
        "warnings": warnings,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Detect repository entry mode (greenfield|in-progress|legacy).")
    parser.add_argument("target", nargs="?", default=".", help="Target repository directory")
    parser.add_argument("--json", action="store_true", dest="as_json", help="Emit JSON output")
    try:
        args = parser.parse_args(argv)
    except SystemExit as exc:
        return 2 if exc.code != 0 else 0

    target = Path(args.target)
    if not target.exists() or not target.is_dir():
        print(f"PATH_NOT_FOUND: {target}", file=sys.stderr)
        return 3

    result = detect_mode(target)
    if args.as_json:
        print(json.dumps(result, indent=2))
    else:
        print(result["mode"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
