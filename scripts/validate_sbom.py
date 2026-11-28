#!/usr/bin/env python3
"""Offline CycloneDX SBOM JSON schema validator (stdlib-only)."""

from __future__ import annotations

import json
import sys
from pathlib import Path


def validate_sbom(path: Path) -> tuple[bool, str]:
    if not path.is_file():
        return False, f"SBOM_INVALID: file not found: {path}"
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:
        return False, f"SBOM_INVALID: malformed JSON ({exc})"

    if not isinstance(data, dict):
        return False, "SBOM_INVALID: root must be a JSON object"
    if data.get("bomFormat") != "CycloneDX":
        return False, f"SBOM_INVALID: bomFormat must be 'CycloneDX' (got {data.get('bomFormat')!r})"
    spec_ver = data.get("specVersion")
    if not isinstance(spec_ver, str) or not spec_ver.strip():
        return False, "SBOM_INVALID: missing or empty specVersion"
    components = data.get("components")
    if not isinstance(components, list) or not components:
        return False, "SBOM_INVALID: components must be a non-empty list"

    for idx, comp in enumerate(components):
        if not isinstance(comp, dict):
            return False, f"SBOM_INVALID: components[{idx}] must be an object"
        name = comp.get("name")
        ver = comp.get("version")
        if not isinstance(name, str) or not name.strip():
            return False, f"SBOM_INVALID: components[{idx}].name missing or empty"
        if not isinstance(ver, str) or not ver.strip():
            return False, f"SBOM_INVALID: components[{idx}].version missing or empty"

    return True, f"SBOM_OK: CycloneDX {spec_ver} ({len(components)} component(s))"


def main(argv: list[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    if len(args) != 1 or args[0].startswith("-"):
        print("USAGE_ERROR: validate_sbom.py <sbom.cdx.json>", file=sys.stderr)
        return 2
    ok, msg = validate_sbom(Path(args[0]))
    if ok:
        print(msg)
        return 0
    print(msg, file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
