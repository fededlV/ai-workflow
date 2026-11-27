#!/usr/bin/env python3
"""Critical+High SARIF/JSON severity gate with expiring waiver support (Spec 006 / S6.5)."""

from __future__ import annotations

import datetime as dt
import json
import sys
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))
import validate_security_exceptions as vse  # noqa: E402

BLOCK_SEVERITIES = {"critical", "high"}


def normalize_severity(raw: str) -> str:
    low = (raw or "low").strip().lower()
    mapping = {"critical": "Critical", "high": "High", "medium": "Medium", "low": "Low"}
    return mapping.get(low, raw.strip() or "Low")


def map_sarif_severity(level: str, sec_score: float | None) -> str:
    lvl = (level or "warning").lower()
    if lvl == "error":
        if sec_score is not None and sec_score >= 9.0:
            return "Critical"
        return "High"
    if lvl == "warning":
        return "Medium"
    return "Low"


def extract_findings(data: dict) -> list[dict[str, str]]:
    findings: list[dict[str, str]] = []
    # 1. SARIF 2.1.0 format
    if "runs" in data and isinstance(data["runs"], list):
        for run in data["runs"]:
            tool_name = str(run.get("tool", {}).get("driver", {}).get("name", "unknown"))
            rules_score: dict[str, float | None] = {}
            rules_level: dict[str, str] = {}
            for r in run.get("tool", {}).get("driver", {}).get("rules", []) or []:
                rid = str(r.get("id", ""))
                score_raw = (r.get("properties") or {}).get("security-severity")
                try:
                    rules_score[rid] = float(score_raw) if score_raw is not None else None
                except (TypeError, ValueError):
                    rules_score[rid] = None
                default_lvl = (r.get("defaultConfiguration") or {}).get("level")
                if isinstance(default_lvl, str) and default_lvl.strip():
                    rules_level[rid] = default_lvl.strip()
            for res in run.get("results", []) or []:
                rid = str(res.get("ruleId", "unknown"))
                score_raw = (res.get("properties") or {}).get("security-severity")
                score = rules_score.get(rid)
                if score_raw is not None:
                    try:
                        score = float(score_raw)
                    except (TypeError, ValueError):
                        pass
                res_level = res.get("level")
                if not isinstance(res_level, str) or not res_level.strip():
                    res_level = rules_level.get(rid, "warning")
                sev = map_sarif_severity(res_level, score)
                findings.append({"tool": tool_name, "rule": rid, "severity": sev})
        return findings

    # 2. Normalized JSON format: {"findings": [{"tool": ..., "rule": ..., "severity": ...}]}
    for item in data.get("findings", []) or []:
        findings.append(
            {
                "tool": str(item.get("tool", "unknown")),
                "rule": str(item.get("rule", "unknown")),
                "severity": normalize_severity(str(item.get("severity", "Low"))),
            }
        )
    return findings


def main(argv: list[str]) -> int:
    today = dt.date.today()
    exceptions_path: Path | None = None
    input_path: Path | None = None

    i = 0
    while i < len(argv):
        if argv[i] == "--today" and i + 1 < len(argv):
            parsed = vse.parse_iso_date(argv[i + 1])
            if parsed is None:
                print(f"INVALID_DATE: bad --today '{argv[i + 1]}'", file=sys.stderr)
                return 2
            today = parsed
            i += 2
        elif argv[i] == "--exceptions" and i + 1 < len(argv):
            exceptions_path = Path(argv[i + 1])
            i += 2
        elif not argv[i].startswith("-"):
            input_path = Path(argv[i])
            i += 1
        else:
            print("Usage: check_severity_gate.py [--today YYYY-MM-DD] [--exceptions <file.json>] <sarif-or-json>", file=sys.stderr)
            return 2

    if input_path is None or not input_path.is_file():
        print("USAGE_ERROR: missing or unreadable scanner output file", file=sys.stderr)
        return 2

    waived_rules: set[tuple[str, str]] = set()
    exc_errors: list[str] = []
    if exceptions_path is not None:
        valid_exc, exc_errors = vse.validate_exceptions_file(exceptions_path, today)
        for e in exc_errors:
            print(e, file=sys.stderr)
        for e in valid_exc:
            waived_rules.add((str(e["tool"]).lower(), str(e["rule"])))

    data = json.loads(input_path.read_text(encoding="utf-8"))
    findings = extract_findings(data)
    blocking: list[dict[str, str]] = []
    for f in findings:
        if f["severity"].lower() in BLOCK_SEVERITIES:
            key = (f["tool"].lower(), f["rule"])
            if key not in waived_rules:
                blocking.append(f)

    if blocking:
        summary = ", ".join(f"{b['tool']}:{b['rule']}({b['severity']})" for b in blocking)
        print(f"SEVERITY_BLOCK: {len(blocking)} unwaived Critical/High finding(s): {summary}", file=sys.stderr)
        return 1

    if exc_errors:
        return 1

    print(f"PASS: 0 blocking findings (total={len(findings)}, waived={len(waived_rules)})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
