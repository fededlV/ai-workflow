#!/usr/bin/env python3
"""Zero-dependency JSON expiring security-exceptions validator (Spec 006 / S6.1)."""

from __future__ import annotations

import datetime as dt
import json
import sys
from pathlib import Path

REQUIRED_FIELDS = ("id", "tool", "rule", "justification", "owner", "expires_on")


def parse_iso_date(raw: str) -> dt.date | None:
    if not isinstance(raw, str) or len(raw) != 10:
        return None
    try:
        return dt.date.fromisoformat(raw)
    except ValueError:
        return None


def validate_exceptions_file(path: Path, today: dt.date) -> tuple[list[dict], list[str]]:
    errors: list[str] = []
    if not path.is_file():
        return [], [f"INVALID_JSON: file not found: {path}"]
    raw = path.read_text(encoding="utf-8", errors="ignore").strip()
    if not raw:
        return [], ["INVALID_JSON: exceptions file is empty"]
    try:
        data = json.loads(raw)
    except json.JSONDecodeError as exc:
        return [], [f"INVALID_JSON: {exc}"]

    entries = data.get("exceptions") if isinstance(data, dict) else data
    if not isinstance(entries, list):
        return [], ["INVALID_JSON: root must be a list or {\"exceptions\": [...]}"]

    seen_ids: set[str] = set()
    valid: list[dict] = []
    for idx, entry in enumerate(entries):
        if not isinstance(entry, dict):
            errors.append(f"INVALID_JSON: entry[{idx}] is not an object")
            continue
        missing = [f for f in REQUIRED_FIELDS if not entry.get(f)]
        if missing:
            errors.append(f"MISSING_FIELD: entry[{idx}] missing {', '.join(missing)}")
            continue
        eid = str(entry["id"])
        if eid in seen_ids:
            errors.append(f"DUPLICATE_ID: duplicate exception id '{eid}'")
            continue
        seen_ids.add(eid)
        exp = parse_iso_date(str(entry["expires_on"]))
        if exp is None:
            errors.append(f"INVALID_DATE: entry '{eid}' has invalid expires_on '{entry['expires_on']}'")
            continue
        if exp <= today:
            errors.append(f"EXPIRED_EXCEPTION: entry '{eid}' expired on {exp.isoformat()} (today={today.isoformat()})")
            continue
        valid.append(entry)

    return valid, errors


def main(argv: list[str]) -> int:
    today = dt.date.today()
    file_arg = ""
    i = 0
    while i < len(argv):
        if argv[i] == "--today" and i + 1 < len(argv):
            parsed = parse_iso_date(argv[i + 1])
            if parsed is None:
                print(f"INVALID_DATE: bad --today value '{argv[i + 1]}'", file=sys.stderr)
                return 2
            today = parsed
            i += 2
        elif not argv[i].startswith("-"):
            file_arg = argv[i]
            i += 1
        else:
            print(f"Usage: validate_security_exceptions.py [--today YYYY-MM-DD] <file.json>", file=sys.stderr)
            return 2

    if not file_arg:
        print("Usage: validate_security_exceptions.py [--today YYYY-MM-DD] <file.json>", file=sys.stderr)
        return 2

    valid, errors = validate_exceptions_file(Path(file_arg), today)
    if errors:
        for e in errors:
            print(e, file=sys.stderr)
        return 1
    print(f"PASS: {len(valid)} valid non-expired exception(s)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
