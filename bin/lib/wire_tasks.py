#!/usr/bin/env python3
"""Safe static task-runner auto-wiring for justfile and Makefile (Spec 014)."""

from __future__ import annotations

import argparse
import json
import os
import re
import stat
import sys
from pathlib import Path

SAFE_SCRIPT_KEY_RE = re.compile(r"^[A-Za-z0-9:_-]+$")
VERBS = (
    "setup",
    "lint",
    "fmt",
    "fmt-fix",
    "test",
    "test-diff",
    "build",
    "scan",
    "e2e",
    "release",
    "doctor",
)


def _is_regular_file(path: Path) -> bool:
    try:
        return not path.is_symlink() and stat.S_ISREG(os.lstat(path).st_mode)
    except OSError:
        return False


def _safe_read_text(path: Path, limit: int = 65536) -> str:
    if not _is_regular_file(path):
        return ""
    try:
        with open(path, "rb") as fh:
            return fh.read(limit).decode("utf-8", errors="ignore")
    except OSError:
        return ""


def _detect_node_pm(target: Path) -> tuple[str, str]:
    if _is_regular_file(target / "pnpm-lock.yaml"):
        return "pnpm", "pnpm install --frozen-lockfile"
    if _is_regular_file(target / "yarn.lock"):
        return "yarn", "yarn install --frozen-lockfile"
    if _is_regular_file(target / "bun.lockb") or _is_regular_file(target / "bun.lock"):
        return "bun", "bun install --frozen-lockfile"
    return "npm", "npm ci"


def detect_recipes(target: Path) -> dict[str, str]:
    """Statically infer safe, runnable commands for standard Command Contract verbs."""
    recipes: dict[str, str] = {}
    if not target.is_dir():
        return recipes

    # 1. Node / TypeScript (package.json)
    pkg_path = target / "package.json"
    if _is_regular_file(pkg_path):
        pm, install_cmd = _detect_node_pm(target)
        recipes.setdefault("setup", install_cmd)
        try:
            pkg_data = json.loads(_safe_read_text(pkg_path))
        except Exception:
            pkg_data = {}
        scripts = pkg_data.get("scripts") if isinstance(pkg_data, dict) else None
        if isinstance(scripts, dict):
            valid_keys = {
                k for k in scripts.keys()
                if isinstance(k, str) and SAFE_SCRIPT_KEY_RE.fullmatch(k)
            }

            def pick(*candidates: str) -> str | None:
                for cand in candidates:
                    if cand in valid_keys:
                        return f"{pm} run {cand}"
                return None

            mappings = {
                "lint": pick("lint", "typecheck"),
                "fmt": pick("format:check", "fmt:check", "prettier:check"),
                "fmt-fix": pick("format:fix", "fmt:fix", "format:write", "format"),
                "test": pick("test"),
                "build": pick("build"),
                "e2e": pick("test:e2e", "e2e"),
            }
            for verb, cmd in mappings.items():
                if cmd:
                    recipes.setdefault(verb, cmd)

    # 1b. Cloudflare Workers (Wrangler dry-run build; never downloads unpinned packages or deploys)
    if any(_is_regular_file(target / wf) for wf in ("wrangler.toml", "wrangler.json", "wrangler.jsonc")):
        pm, _ = _detect_node_pm(target)
        if pm in ("pnpm", "yarn"):
            wrangler_build = f"{pm} exec wrangler deploy --dry-run --outdir .wrangler/dry-run"
        elif pm == "bun":
            wrangler_build = "bun run wrangler deploy --dry-run --outdir .wrangler/dry-run"
        else:
            wrangler_build = "npx --no-install wrangler deploy --dry-run --outdir .wrangler/dry-run"
        recipes.setdefault("build", wrangler_build)

    # 2. Python (pyproject.toml)
    py_path = target / "pyproject.toml"
    if _is_regular_file(py_path):
        py_text = _safe_read_text(py_path).lower()
        if _is_regular_file(target / "uv.lock"):
            recipes.setdefault("setup", "uv sync")
        else:
            recipes.setdefault("setup", 'pip install -e ".[dev]"')
        if "ruff" in py_text:
            recipes.setdefault("lint", "ruff check .")
            recipes.setdefault("fmt", "ruff format --check .")
            recipes.setdefault("fmt-fix", "ruff format .")
        if "pytest" in py_text:
            recipes.setdefault("test", "pytest")

    # 3. Go (go.mod)
    if _is_regular_file(target / "go.mod"):
        recipes.setdefault("setup", "go mod download")
        recipes.setdefault("lint", "go vet ./...")
        recipes.setdefault("fmt", 'test -z "$(gofmt -l .)"')
        recipes.setdefault("fmt-fix", "gofmt -w .")
        recipes.setdefault("test", "go test ./...")
        recipes.setdefault("build", "go build ./...")

    # 4. Infra (OpenTofu / Terraform)
    infra_dir = target / "infra"
    has_infra_tf = False
    if infra_dir.is_dir() and not infra_dir.is_symlink():
        try:
            has_infra_tf = any(e.name.endswith(".tf") and _is_regular_file(e) for e in infra_dir.iterdir())
        except OSError:
            has_infra_tf = False
    if has_infra_tf:
        recipes.setdefault("lint", "tofu -chdir=infra validate")
        recipes.setdefault("fmt", "tofu fmt -check -recursive infra")
        recipes.setdefault("fmt-fix", "tofu fmt -recursive infra")

    return recipes


def render_justfile(recipes: dict[str, str]) -> str:
    lines = [
        "# Unified 10-Verb Command Contract (just primary)",
        "# Auto-wired from detected project manifests; replace remaining TODOs as needed.",
        "",
        'set shell := ["bash", "-euo", "pipefail", "-c"]',
        "",
        "default:",
        "    @just --list",
    ]
    for verb in VERBS:
        lines.append("")
        lines.append(f"{verb}:")
        if verb in recipes:
            lines.append(f"    {recipes[verb]}")
        else:
            lines.append(f'    @echo "TODO: configure \'{verb}\' in justfile" >&2; exit 1')
    return "\n".join(lines) + "\n"


def render_makefile(recipes: dict[str, str]) -> str:
    phony = " ".join(["help", *VERBS])
    lines = [
        "# Unified 10-Verb Command Contract (Makefile fallback)",
        "# Auto-wired from detected project manifests; replace remaining TODOs as needed.",
        "",
        "SHELL := /usr/bin/env bash",
        ".SHELLFLAGS := -euo pipefail -c",
        "",
        f".PHONY: {phony}",
        "",
        "help:",
        "\t@echo 'Available targets: setup lint fmt fmt-fix test test-diff build scan e2e release doctor'",
    ]
    for verb in VERBS:
        lines.append("")
        lines.append(f"{verb}:")
        if verb in recipes:
            make_cmd = recipes[verb].replace("$(", "$$(")
            lines.append(f"\t{make_cmd}")
        else:
            lines.append(f'\t@echo "TODO: configure \'{verb}\' in Makefile" >&2; exit 1')
    return "\n".join(lines) + "\n"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Render auto-wired justfile or Makefile.")
    parser.add_argument("target", nargs="?", default=".", help="Target repository directory")
    parser.add_argument("--runner", required=True, choices=("just", "make"))
    try:
        args = parser.parse_args(argv)
    except SystemExit as exc:
        return 2 if exc.code != 0 else 0

    recipes = detect_recipes(Path(args.target))
    if args.runner == "just":
        sys.stdout.write(render_justfile(recipes))
    else:
        sys.stdout.write(render_makefile(recipes))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
