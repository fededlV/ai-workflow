#!/usr/bin/env python3
"""Deterministic stack pack detector, topological/kind sorter, and pack file resolver."""

from __future__ import annotations

import argparse
import heapq
import json
import os
import re
import stat
import sys
from pathlib import Path
from typing import Any

KIND_ORDER = {"core": 0, "lang": 1, "domain": 2}


def _safe_read_text(path: Path, limit: int = 65536) -> str:
    try:
        if path.is_symlink():
            return ""
        st = os.lstat(path)
        if not stat.S_ISREG(st.st_mode):
            return ""
        with open(path, "rb") as fh:
            return fh.read(limit).decode("utf-8", errors="ignore")
    except OSError:
        return ""


def load_packs(packs_dir: Path) -> dict[str, dict[str, Any]]:
    packs: dict[str, dict[str, Any]] = {}
    if not packs_dir.is_dir():
        return packs
    for pdir in sorted(packs_dir.iterdir()):
        if not pdir.is_dir() or pdir.name.startswith("_"):
            continue
        mfile = pdir / "pack.json"
        if not mfile.is_file():
            continue
        try:
            data = json.loads(mfile.read_text(encoding="utf-8"))
        except Exception:
            continue
        if isinstance(data, dict) and isinstance(data.get("name"), str):
            data["_dir"] = pdir
            packs[data["name"]] = data
    return packs


def detect_stack_packs(target: Path, available: dict[str, dict[str, Any]]) -> tuple[list[str], list[str]]:
    detected: set[str] = {"core"}
    signals: list[str] = ["default:core"]
    if not target.is_dir():
        return ["core"], signals

    # Python
    py_text = ""
    for fname in ("pyproject.toml", "requirements.txt"):
        fpath = target / fname
        if fpath.is_file() and not fpath.is_symlink():
            detected.add("lang-python")
            signals.append(f"file:{fname}")
            py_text += "\n" + _safe_read_text(fpath).lower()
    if py_text and re.search(r"\b(fastapi|flask|django)\b", py_text):
        detected.add("api")
        signals.append("dep:python-api")

    # TypeScript / Node / Web / Mobile
    ts_found = False
    pkg_text = ""
    if (target / "tsconfig.json").is_file() and not (target / "tsconfig.json").is_symlink():
        ts_found = True
        signals.append("file:tsconfig.json")
    pkg_file = target / "package.json"
    if pkg_file.is_file() and not pkg_file.is_symlink():
        ts_found = True
        signals.append("file:package.json")
        pkg_text = _safe_read_text(pkg_file).lower()
    if ts_found:
        detected.add("lang-ts")
    if pkg_text:
        if re.search(r'"(react-native|expo)"', pkg_text):
            detected.add("mobile")
            signals.append("dep:mobile")
        if re.search(r'"(react|react-dom|vue|svelte|next|vite)"', pkg_text):
            detected.add("web")
            signals.append("dep:web")
        if re.search(r'"(express|fastify|@nestjs/core|nestjs)"', pkg_text):
            detected.add("api")
            signals.append("dep:node-api")

    # Go & Java
    if (target / "go.mod").is_file() and not (target / "go.mod").is_symlink():
        detected.add("lang-go")
        signals.append("file:go.mod")
    for jf in ("pom.xml", "build.gradle", "build.gradle.kts"):
        if (target / jf).is_file() and not (target / jf).is_symlink():
            detected.add("lang-java")
            signals.append(f"file:{jf}")
            break

    filtered = [p for p in detected if p in available]
    return filtered, signals


def resolve_and_order_packs(selected: list[str], available: dict[str, dict[str, Any]]) -> list[str]:
    expanded: set[str] = set()
    queue = list(selected)
    while queue:
        name = queue.pop(0)
        if name in expanded:
            continue
        if name not in available:
            raise KeyError(name)
        expanded.add(name)
        for req in available[name].get("requires", []):
            if req not in expanded:
                queue.append(req)
    if "core" in available:
        expanded.add("core")

    # Kahn's topological sort using priority queue keyed by (kind_rank, name)
    in_degree: dict[str, int] = {n: 0 for n in expanded}
    dependents: dict[str, list[str]] = {n: [] for n in expanded}
    for n in expanded:
        for req in available[n].get("requires", []):
            if req in expanded:
                in_degree[n] += 1
                dependents[req].append(n)

    def sort_key(n: str) -> tuple[int, str]:
        return (KIND_ORDER.get(str(available[n].get("kind", "domain")), 99), n)

    heap: list[tuple[int, str]] = [sort_key(n) for n, deg in in_degree.items() if deg == 0]
    heapq.heapify(heap)
    ordered: list[str] = []
    while heap:
        _, cur = heapq.heappop(heap)
        ordered.append(cur)
        for dep in dependents[cur]:
            in_degree[dep] -= 1
            if in_degree[dep] == 0:
                heapq.heappush(heap, sort_key(dep))

    if len(ordered) != len(expanded):
        raise ValueError("requires cycle detected in selected packs")
    return ordered


def collect_pack_exports(
    ordered_packs: list[str],
    available: dict[str, dict[str, Any]],
    ci_provider: str = "both",
) -> list[tuple[str, str]]:
    """Return list of (abs_src_path, rel_dest_path) for pack files and copied skills."""
    entries: list[tuple[str, str]] = []
    seen_rel: set[str] = set()

    for pname in ordered_packs:
        pinfo = available[pname]
        pdir: Path = pinfo["_dir"]
        files_root = pdir / "files"
        for exp in pinfo.get("exports", []):
            rel = exp.lstrip("/")
            if ci_provider == "github-actions" and rel == ".gitlab-ci.yml":
                continue
            if ci_provider == "gitlab-ci" and rel == ".github/workflows/ci.yml":
                continue
            src = files_root / rel
            if src.is_file() and not src.is_symlink() and rel not in seen_rel:
                seen_rel.add(rel)
                entries.append((str(src.resolve()), rel))

        # Portable copy of pack-scoped skills into both .agents/skills/ and .claude/skills/
        for sname in pinfo.get("skills", []):
            sdir = pdir / "skills" / sname
            if not sdir.is_dir() or sdir.is_symlink():
                continue
            for sfile in sorted(sdir.rglob("*")):
                if not sfile.is_file() or sfile.is_symlink():
                    continue
                sub_rel = sfile.relative_to(sdir).as_posix()
                for target_prefix in (f".agents/skills/{sname}", f".claude/skills/{sname}"):
                    dest_rel = f"{target_prefix}/{sub_rel}"
                    if dest_rel not in seen_rel:
                        seen_rel.add(dest_rel)
                        entries.append((str(sfile.resolve()), dest_rel))
    return entries


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Detect and resolve AI-Workflow packs.")
    parser.add_argument("target", nargs="?", default=".", help="Target repository directory")
    parser.add_argument("--packs", default="", help="Comma-separated pack names override")
    parser.add_argument("--packs-dir", default="", help="Override packs directory")
    parser.add_argument("--ci-provider", default="both", choices=("both", "github-actions", "gitlab-ci"))
    parser.add_argument("--json", action="store_true", dest="as_json", help="Emit JSON output")
    parser.add_argument("--list-files", action="store_true", help="Emit TAB-separated src<TAB>rel_dst lines")
    try:
        args = parser.parse_args(argv)
    except SystemExit as exc:
        return 2 if exc.code != 0 else 0

    default_root = Path(__file__).resolve().parent.parent.parent
    root = Path(os.environ.get("AI_WORKFLOW_ROOT", str(default_root)))
    packs_dir = Path(args.packs_dir) if args.packs_dir else Path(
        os.environ.get("AI_WORKFLOW_PACKS_DIR", str(root / "packs"))
    )
    available = load_packs(packs_dir)

    if args.packs.strip():
        raw_req = [p.strip() for p in args.packs.split(",") if p.strip()]
        signals = [f"explicit:{p}" for p in raw_req]
        try:
            ordered = resolve_and_order_packs(raw_req, available)
        except KeyError as exc:
            print(f"PACK_NOT_FOUND: unknown pack '{exc.args[0]}'", file=sys.stderr)
            return 3
    else:
        detected, signals = detect_stack_packs(Path(args.target), available)
        ordered = resolve_and_order_packs(detected, available)

    if args.list_files:
        for src, rel in collect_pack_exports(ordered, available, ci_provider=args.ci_provider):
            print(f"{src}\t{rel}")
        return 0

    payload = {"packs": ordered, "signals": signals}
    if args.as_json:
        print(json.dumps(payload, indent=2))
    else:
        print(",".join(ordered))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
