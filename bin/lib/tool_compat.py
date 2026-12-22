#!/usr/bin/env python3
"""Third-party tool contracts and ownership map (Spec 027, ADR 0012)."""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any, Callable

TOOLS = ("claude", "agy", "engram", "gentle-ai", "codebase-memory-mcp")
CONTRACTS_FILE = "tool-contracts.json"
OWNERSHIP_FILE = "ownership.json"
OWNERS = ("ai-workflow", "user", *TOOLS)
KIND_KEY = {"symlink": "source", "ledger": "locally_patched", "json-state": "expect", "shared": "writers", "vendor": None}
READ_ONLY_COMMANDS = (["review", "capabilities"],)  # besides any command that ends in --help
STRICT_VERSION_RE = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+")


def parse_version(text: str) -> tuple[int, int, int]:
    major, minor, patch = text.split(".")
    return int(major), int(minor), int(patch)


def _is_text(value: Any) -> bool:
    return isinstance(value, str) and bool(value.strip())


def _is_text_list(value: Any) -> bool:
    return isinstance(value, list) and bool(value) and all(_is_text(v) for v in value)


def _is_repo_path(value: Any, root: Path) -> bool:
    if not _is_text(value) or Path(value).is_absolute() or ".." in Path(value).parts:
        return False
    return (root / value).exists()


def _key_errors(label: str, obj: dict, required: set[str], optional: frozenset[str] = frozenset()) -> list[str]:
    errors = [f"{label}: missing key '{k}'" for k in sorted(required - obj.keys())]
    return errors + [f"{label}: unknown key '{k}'" for k in sorted(obj.keys() - required - optional)]


def _root_errors(data: Any, body_key: str) -> list[str]:
    if not isinstance(data, dict):
        return ["root must be a JSON object"]
    version = data.get("schema_version")
    if type(version) is not int or version != 1:
        return [f"schema_version must be 1 (got {version!r})"]
    return _key_errors("root", data, {"schema_version", body_key})


def _probe_errors(label: str, probe: Any) -> list[str]:
    if not isinstance(probe, dict):
        return [f"{label} must be an object"]
    if ("contains" in probe) == ("json" in probe):
        return [f"{label} must have exactly one of 'contains' and 'json'"]
    errors = _key_errors(label, probe, {"id", "args"}, frozenset({"contains", "json"}))
    if not _is_text(probe.get("id")):
        errors.append(f"{label}: id must be a non-empty string")
    args = probe.get("args")
    if not _is_text_list(args) or not (args[-1] == "--help" or args in READ_ONLY_COMMANDS):
        errors.append(f"{label}: args are not read-only (they must end in --help or be a known read-only command)")
    if "contains" in probe and not _is_text_list(probe["contains"]):
        errors.append(f"{label}: contains must be a non-empty list of strings")
    if "json" in probe and not (isinstance(probe["json"], dict) and probe["json"] and all(map(_is_text, probe["json"]))):
        errors.append(f"{label}: json must be a non-empty object of dotted paths")
    return errors


def contract_errors(data: Any, root: Path) -> list[str]:
    """Return every defect of a parsed tool-contracts.json."""
    errors = _root_errors(data, "tools")
    if errors:
        return errors
    tools = data["tools"]
    if not isinstance(tools, dict):
        return ["tools must be a JSON object"]
    errors += [f"missing tool '{name}'" for name in TOOLS if name not in tools]
    errors += [f"unknown tool '{name}'" for name in tools if name not in TOOLS]
    for name in (n for n in TOOLS if n in tools):
        tool = tools[name]
        if not isinstance(tool, dict):
            errors.append(f"{name} must be a JSON object")
            continue
        errors += _key_errors(name, tool, {"min", "tested", "used_by", "probes"})
        bad = [k for k in ("min", "tested") if not (_is_text(tool.get(k)) and STRICT_VERSION_RE.fullmatch(tool[k]))]
        errors += [f"{name}: {k} must be X.Y.Z (got {tool.get(k)!r})" for k in bad]
        if not bad and parse_version(tool["min"]) > parse_version(tool["tested"]):
            errors.append(f"{name}: min {tool['min']} is greater than tested {tool['tested']}")
        used_by = tool.get("used_by")
        if not isinstance(used_by, list) or not used_by:
            errors.append(f"{name}: used_by must be a non-empty list of repository paths")
        else:
            errors += [f"{name}: used_by path does not exist: {p!r}" for p in used_by if not _is_repo_path(p, root)]
        probes = tool.get("probes")
        if not isinstance(probes, list) or not probes:
            errors.append(f"{name}: probes must be a non-empty list")
            continue
        seen: list[Any] = []
        for i, probe in enumerate(probes):
            probe_id = probe.get("id") if isinstance(probe, dict) else None
            errors += _probe_errors(f"{name}: probe {probe_id or i!r}", probe)
            if probe_id is not None and probe_id in seen:
                errors.append(f"{name}: duplicate probe id {probe_id!r}")
            seen.append(probe_id)
    return errors


def _kind_errors(label: str, surface: dict, root: Path) -> list[str]:
    kind, errors = surface["kind"], []
    if kind == "symlink":
        source = surface["source"]
        if surface["owner"] != "ai-workflow":
            errors.append(f"{label}: owner of a symlink must be ai-workflow")
        if not _is_text(source) or surface["path"].endswith("/*") != source.endswith("/*"):
            errors.append(f"{label}: path and source must both end in /*, or neither")
        elif not _is_repo_path(source.removesuffix("/*"), root):
            errors.append(f"{label}: source does not exist in the repository: {source!r}")
    elif kind == "ledger":
        patched = surface["locally_patched"]
        if not isinstance(patched, dict):
            errors.append(f"{label}: locally_patched must be an object of file name to reason")
        else:
            errors += [f"{label}: locally_patched[{n!r}] needs a reason" for n, why in patched.items() if not _is_text(why)]
    elif kind == "json-state" and not (isinstance(surface["expect"], dict) and surface["expect"]):
        errors.append(f"{label}: expect must be a non-empty object")
    elif kind == "shared":
        writers = surface["writers"]
        if not _is_text_list(writers) or any(w not in OWNERS for w in writers):
            errors.append(f"{label}: writers must be a non-empty list of known owners (got {writers!r})")
    return errors


def ownership_errors(data: Any, root: Path) -> list[str]:
    """Return every defect of a parsed ownership.json."""
    errors = _root_errors(data, "surfaces")
    if errors:
        return errors
    if not isinstance(data["surfaces"], list) or not data["surfaces"]:
        return ["surfaces must be a non-empty list"]
    seen: set[str] = set()
    for i, surface in enumerate(data["surfaces"]):
        if not isinstance(surface, dict):
            errors.append(f"surfaces[{i}] must be a JSON object")
            continue
        path = surface.get("path")
        if not _is_text(path) or not path.startswith("~/") or ".." in Path(path).parts:
            errors.append(f"surfaces[{i}]: path must start with ~/ and must not contain '..' (got {path!r})")
            continue
        if path in seen:
            errors.append(f"duplicate path {path}")
        seen.add(path)
        kind, owner = surface.get("kind"), surface.get("owner")
        if not isinstance(kind, str) or kind not in KIND_KEY:
            errors.append(f"{path}: unknown kind {kind!r}")
            continue
        kind_key = KIND_KEY[kind]
        found = _key_errors(path, surface, {"path", "owner", "kind", "updated_by"} | ({kind_key} if kind_key else set()))
        if "owner" in surface and owner not in OWNERS:
            found.append(f"{path}: unknown owner {owner!r}")
        if "updated_by" in surface and not _is_text(surface["updated_by"]):
            found.append(f"{path}: updated_by must be a non-empty string")
        errors += found or _kind_errors(path, surface, root)
    return errors


def load_policy(path: Path, root: Path, check: Callable[[Any, Path], list[str]]) -> tuple[Any, list[str]]:
    """Read and validate a policy file; the data is only usable when there are no errors."""
    if not path.is_file():
        return None, [f"missing required policy file ({path})"]
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        return None, [f"invalid JSON ({exc})"]
    return data, check(data, root)
