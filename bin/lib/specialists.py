#!/usr/bin/env python3
"""Choose the specialist reviewers of a diff by fixed path rules, without a model call (Spec 032)."""

from __future__ import annotations

import argparse
import json
import re
import sys
from fnmatch import fnmatchcase
from pathlib import Path
from typing import Any, NoReturn

POLICY = Path(__file__).resolve().parents[2] / "policies" / "review-specialists.json"
MAX_SPECIALISTS = 2
RESERVED_IDS = ("general", "adjudication")  # The names of the other parts of an audit.
HEADER = b"diff --git "
# How a line inside a file section starts. Git writes an empty context line as "" with diff.suppressBlankEmpty.
SECTION_LINE = re.compile(
    rb"[ +\-\\]|@@ |index |(?:old|new|deleted file|new file) mode |Binary files |\Z"
)
ESCAPE = re.compile(rb"\\([0-7]{3}|.)", re.DOTALL)
ESCAPED = {b"a": b"\a", b"b": b"\b", b"t": b"\t", b"n": b"\n", b"v": b"\v", b"f": b"\f", b"r": b"\r"}


class SpecialistsError(Exception):
    """An invalid policy, list of IDs or diff."""


def key_errors(where: str, value: dict[str, Any], keys: set[str]) -> list[str]:
    errors = [f"{where} has no key {key!r}" for key in sorted(keys - set(value))]
    return errors + [f"{where} has the unknown key {key!r}" for key in sorted(set(value) - keys)]


def policy_errors(data: Any) -> list[str]:
    """Return every violation of the policy format, except a prompt without a file."""
    if not isinstance(data, dict):
        return ["the root must be a JSON object"]
    errors = key_errors("the root", data, {"schema_version", "specialists"})
    if "schema_version" in data and (type(data["schema_version"]) is not int or data["schema_version"] != 1):
        errors.append(f"schema_version must be 1 (got {data['schema_version']!r})")
    entries = data.get("specialists", [])
    if not isinstance(entries, list):
        return [*errors, "specialists must be a list"]
    seen: set[str] = set()
    for index, entry in enumerate(entries):
        where = f"specialists[{index}]"
        if not isinstance(entry, dict):
            errors.append(f"{where} must be a JSON object")
            continue
        errors += key_errors(where, entry, {"id", "prompt", "paths"})
        name, prompt, paths = entry.get("id", ""), entry.get("prompt", ""), entry.get("paths", [])
        if "id" in entry:
            if not isinstance(name, str) or not re.fullmatch(r"[a-z][a-z0-9-]*", name) or name in RESERVED_IDS:
                errors.append(f"{where}.id is not a valid ID (got {name!r})")
            elif name in seen:
                errors.append(f"{where}.id {name!r} is repeated")
            else:
                seen.add(name)
        if "prompt" in entry and not (isinstance(prompt, str) and re.fullmatch(r"reviewer/[a-z0-9-]+", prompt)):
            errors.append(f"{where}.prompt must be a reviewer prompt ID (got {prompt!r})")
        if "paths" in entry:
            if not isinstance(paths, list) or not paths or not all(isinstance(p, str) and p for p in paths):
                errors.append(f"{where}.paths must be a non-empty list of non-empty strings")
    return errors


def load_policy(path: Path = POLICY) -> list[dict[str, Any]]:
    """Return the specialists in policy order."""
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        raise SpecialistsError(f"{path.name} cannot be read as JSON: {exc}") from None
    if errors := policy_errors(data):
        raise SpecialistsError(f"{path.name}: {'; '.join(errors)}")
    return data["specialists"]


def parse_ids(value: str, specialists: list[dict[str, Any]]) -> list[str]:
    """Read a comma-separated list of specialist IDs."""
    names = [name.strip() for name in value.split(",")]
    known = [entry["id"] for entry in specialists]
    for name in names:
        if name not in known:
            raise SpecialistsError(f"unknown specialist {name!r} (known: {', '.join(known) or 'none'})")
        if names.count(name) > 1:
            raise SpecialistsError(f"specialist {name!r} is repeated")
    if len(names) > MAX_SPECIALISTS:
        raise SpecialistsError(f"at most {MAX_SPECIALISTS} specialists are allowed (got {len(names)})")
    return names


def unquote(name: bytes) -> bytes:
    """Undo the quotes that Git adds to names with special characters."""
    if len(name) < 2 or name[:1] != b'"' or name[-1:] != b'"':
        return name
    return ESCAPE.sub(lambda m: bytes([int(m[1], 8) & 255]) if len(m[1]) == 3 else ESCAPED.get(m[1], m[1]), name[1:-1])


def header_path(line: bytes) -> bytes:
    """Return the path of a `diff --git a/<path> b/<path>` line. Without renames both halves name the same file."""
    names = line[len(HEADER):]
    middle = len(names) // 2
    old, new = unquote(names[:middle]), unquote(names[middle + 1:])
    if names[middle:middle + 1] != b" " or old[:2] != b"a/" or new[:2] != b"b/" or old[2:] != new[2:] or not old[2:]:
        raise SpecialistsError(f"cannot read the file name in {line!r}")
    return old[2:]


def file_sections(diff: bytes) -> list[tuple[str, bytes]]:
    """Split a diff into (path, section). Bytes of a path that are not UTF-8 become surrogate escapes."""
    before, *chunks = re.split(rb"^(?=diff --git )", diff, flags=re.MULTILINE)
    if before or not chunks:
        raise SpecialistsError("the diff does not start with a file section")
    sections = []
    for chunk in chunks:
        header, *lines = chunk.removesuffix(b"\n").split(b"\n")
        path = header_path(header).decode("utf-8", "surrogateescape")
        if not all(SECTION_LINE.match(line) for line in lines):
            raise SpecialistsError(f"the section of {path!r} has a line that is not part of a diff")
        sections.append((path, chunk))
    return sections


def extract(sections: list[tuple[str, bytes]], wanted: Any) -> bytes:
    """Return the complete sections of the wanted paths, in diff order."""
    if not isinstance(wanted, list) or not wanted or not all(isinstance(path, str) for path in wanted):
        raise SpecialistsError("stdin must be a non-empty JSON list of paths")
    if missing := set(wanted) - {path for path, _ in sections}:
        raise SpecialistsError(f"the diff has no section for {min(missing)!r}")
    return b"".join(section for path, section in sections if path in wanted)


def select(paths: list[str], also: list[str], specialists: list[dict[str, Any]]) -> dict[str, Any]:
    """Put the named specialists first and then the matches in policy order, up to the limit."""
    by_id = {entry["id"]: entry for entry in specialists}
    chosen = [{"id": name, "prompt": by_id[name]["prompt"], "paths": None} for name in also]
    candidates = [path for path in paths if not path.startswith("specs/")]
    for entry in specialists:
        matching = [path for path in candidates if any(fnmatchcase(path.lower(), rule) for rule in entry["paths"])]
        if matching and entry["id"] not in also:
            chosen.append({"id": entry["id"], "prompt": entry["prompt"], "paths": matching})
    return {"selected": chosen[:MAX_SPECIALISTS], "skipped": [entry["id"] for entry in chosen[MAX_SPECIALISTS:]]}


class Parser(argparse.ArgumentParser):
    def error(self, message: str) -> NoReturn:
        raise SpecialistsError(message)


def main(argv: list[str]) -> int:
    parser = Parser(prog="specialists.py", description=__doc__, allow_abbrev=False)
    sub = parser.add_subparsers(dest="command", required=True)
    choose = sub.add_parser("select", help="Print the specialists for a diff as one JSON object", allow_abbrev=False)
    cut = sub.add_parser("extract", help="Print the sections of the paths in the JSON list on stdin", allow_abbrev=False)
    for command in (choose, cut):
        command.add_argument("--patch", type=Path, required=True, help="Diff made by `ai-workflow review audit`")
    choose.add_argument("--also", metavar="ID[,ID]", help="Specialists to include with the complete diff")
    try:
        args = parser.parse_args(argv)
        if args.command == "extract":
            output = extract(file_sections(args.patch.read_bytes()), json.load(sys.stdin))
        else:
            specialists = load_policy()
            also = [] if args.also is None else parse_ids(args.also, specialists)
            paths = list(dict.fromkeys(path for path, _ in file_sections(args.patch.read_bytes())))
            output = json.dumps(select(paths, also, specialists)).encode() + b"\n"
    except (SpecialistsError, OSError, ValueError) as exc:
        print("ERROR: " + " ".join(str(exc).split()), file=sys.stderr)
        return 2
    sys.stdout.buffer.write(output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
