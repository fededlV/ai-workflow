#!/usr/bin/env python3
"""Local workflow telemetry & DORA metrics aggregator (Spec 013)."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import statistics
import subprocess
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any

TOKEN_FIELDS = ("input_tokens", "output_tokens", "cache_read_tokens", "cache_write_tokens", "thinking_tokens")
SINCE_RE = re.compile(r"^([1-9][0-9]*)d$")


def resolve_state_dir() -> Path:
    explicit = os.environ.get("AI_WORKFLOW_STATE_DIR", "").strip()
    if explicit:
        return Path(explicit)
    xdg = os.environ.get("XDG_STATE_HOME", "").strip()
    if xdg:
        return Path(xdg) / "ai-workflow"
    return Path.home() / ".local" / "state" / "ai-workflow"


def parse_iso_utc(ts: str) -> datetime | None:
    try:
        cleaned = str(ts).strip().strip('"').strip("'").replace("Z", "+00:00")
        dt = datetime.fromisoformat(cleaned)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt.astimezone(timezone.utc)
    except Exception:
        return None


def resolve_canonical_repo_root(project_dir: Path) -> Path:
    """Resolve main git repo root (mapping subdirs and sibling worktrees identically)."""
    p = project_dir.resolve()
    try:
        res = subprocess.run(
            ["git", "-C", str(p), "rev-parse", "--git-common-dir"],
            capture_output=True,
            text=True,
        )
        if res.returncode == 0 and res.stdout.strip():
            common = Path(res.stdout.strip())
            if not common.is_absolute():
                common = (p / common).resolve()
            else:
                common = common.resolve()
            if common.name == ".git":
                return common.parent
    except OSError:
        pass
    return p


def compute_project_hash(project_dir: Path) -> str:
    return hashlib.sha256(str(resolve_canonical_repo_root(project_dir)).encode("utf-8")).hexdigest()[:16]


def parse_incident_frontmatter(path: Path) -> dict[str, str]:
    lines = path.read_text(encoding="utf-8", errors="ignore").splitlines()
    if not lines or lines[0].strip() != "---":
        return {}
    meta: dict[str, str] = {}
    for line in lines[1:]:
        if line.strip() == "---":
            break
        if ":" in line:
            k, v = line.split(":", 1)
            meta[k.strip()] = v.strip().strip('"').strip("'")
    return meta


def collect_git_dora(project_dir: Path, cutoff: datetime) -> tuple[int, float | None]:
    if not project_dir.is_dir():
        return 0, None
    probe = subprocess.run(
        ["git", "-C", str(project_dir), "rev-parse", "--is-inside-work-tree"],
        capture_output=True,
        text=True,
    )
    if probe.returncode != 0 or probe.stdout.strip() != "true":
        return 0, None

    res = subprocess.run(
        [
            "git",
            "-C",
            str(project_dir),
            "for-each-ref",
            "--format=%(refname:short)\t%(creatordate:iso-strict)\t%(*authordate:iso-strict)\t%(authordate:iso-strict)",
            "refs/tags/v*",
        ],
        capture_output=True,
        text=True,
    )
    if res.returncode != 0:
        return 0, None

    releases = 0
    lead_hours: list[float] = []
    for line in res.stdout.splitlines():
        parts = line.split("\t")
        if len(parts) < 2:
            continue
        tag_dt = parse_iso_utc(parts[1])
        if tag_dt is None or tag_dt < cutoff:
            continue
        releases += 1
        deref_auth = parts[2] if len(parts) > 2 else ""
        light_auth = parts[3] if len(parts) > 3 else ""
        auth_dt = parse_iso_utc(deref_auth or light_auth) or tag_dt
        if auth_dt is not None:
            delta_h = max(0.0, (tag_dt - auth_dt).total_seconds() / 3600.0)
            lead_hours.append(delta_h)

    median_lt = round(statistics.median(lead_hours), 2) if lead_hours else None
    return releases, median_lt


def collect_incidents(project_dir: Path, cutoff: datetime) -> tuple[int, int, float | None]:
    inc_dir = project_dir / "docs" / "sre" / "incidents"
    if not inc_dir.is_dir():
        return 0, 0, None

    total = 0
    release_caused = 0
    mttrs: list[float] = []
    for md in sorted(inc_dir.glob("*.md")):
        meta = parse_incident_frontmatter(md)
        det = parse_iso_utc(meta.get("detected_at", ""))
        if det is None or det < cutoff:
            continue
        total += 1
        if meta.get("caused_by_release", "").lower() in ("true", "yes", "1"):
            release_caused += 1
        res_dt = parse_iso_utc(meta.get("resolved_at", ""))
        if res_dt is not None and res_dt >= det:
            mttrs.append((res_dt - det).total_seconds() / 3600.0)

    median_mttr = round(statistics.median(mttrs), 2) if mttrs else None
    return total, release_caused, median_mttr


def summarize_usage(records: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Total runs and tokens per agent, model, effort and prompt. Vendors count differently, so agents stay apart."""
    groups: dict[tuple[str | None, ...], dict[str, Any]] = {}
    for rec in records:
        keys = {k: rec[k] if isinstance(rec.get(k), str) else None for k in ("agent", "model", "effort", "prompt_id")}
        entry = groups.setdefault(tuple(keys.values()), {
            **keys, "runs": 0, "failed_runs": 0, "quota_failures": 0, "runs_with_usage": 0,
            **dict.fromkeys(TOKEN_FIELDS, 0),
        })
        exit_code = rec.get("exit_code", 0)
        tokens = {f: rec[f] for f in TOKEN_FIELDS if type(rec.get(f)) is int and rec[f] >= 0}
        entry["runs"] += 1
        entry["failed_runs"] += exit_code != 0
        entry["quota_failures"] += exit_code == 6
        entry["runs_with_usage"] += bool(tokens)
        for field, value in tokens.items():
            entry[field] += value
    return [groups[k] for k in sorted(groups, key=lambda k: tuple(v or "" for v in k))]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Summarize local AI-Workflow telemetry and DORA metrics.")
    parser.add_argument("--project", default="", help="Optional project directory to scope telemetry & DORA")
    parser.add_argument("--since", default="30d", help="Lookback window in days (e.g. 30d)")
    parser.add_argument("--json", action="store_true", dest="as_json", help="Emit JSON output")
    try:
        args = parser.parse_args(argv)
    except SystemExit as exc:
        return 2 if exc.code != 0 else 0

    m_since = SINCE_RE.match(args.since.strip())
    if not m_since:
        print(f"USAGE_ERROR: invalid --since '{args.since}' (expected <positive-int>d, e.g. 30d)", file=sys.stderr)
        return 2
    window_days = int(m_since.group(1))
    if window_days > 3650:
        print(f"USAGE_ERROR: --since '{args.since}' exceeds max 3650d", file=sys.stderr)
        return 2
    now = datetime.now(timezone.utc)
    cutoff = now - timedelta(days=window_days)

    project_dir = Path(args.project).resolve() if args.project else Path.cwd().resolve()
    project_hash = compute_project_hash(project_dir) if args.project else ""

    log_path = resolve_state_dir() / "telemetry.jsonl"
    malformed_lines = 0
    tiers_raw: dict[str, list[dict[str, Any]]] = {}
    total_tasks = 0

    if log_path.is_file():
        for idx, raw_line in enumerate(log_path.read_text(encoding="utf-8", errors="ignore").splitlines(), start=1):
            stripped = raw_line.strip()
            if not stripped:
                continue
            try:
                rec = json.loads(stripped)
                if not isinstance(rec, dict):
                    raise ValueError("not an object")
            except Exception:
                malformed_lines += 1
                print(f"WARN: skipping malformed telemetry line {idx}", file=sys.stderr)
                continue
            ts = parse_iso_utc(str(rec.get("timestamp", "")))
            if ts is not None and ts < cutoff:
                continue
            if project_hash and rec.get("project_hash") != project_hash:
                continue
            total_tasks += 1
            raw_tier = str(rec.get("tier") or "")
            tkey = raw_tier if raw_tier in ("Tier 1", "Tier 2", "Tier 3") else "unspecified"
            tiers_raw.setdefault(tkey, []).append(rec)

    per_tier: dict[str, dict[str, Any]] = {}
    for tkey in sorted(tiers_raw):
        recs = tiers_raw[tkey]
        iters: list[int] = []
        for r in recs:
            raw_it = r.get("iterations", 1)
            iters.append(raw_it if isinstance(raw_it, int) and not isinstance(raw_it, bool) and raw_it >= 1 else 1)
        findings = [
            r["verifier_findings"]
            for r in recs
            if isinstance(r.get("verifier_findings"), int) and not isinstance(r.get("verifier_findings"), bool)
        ]
        per_tier[tkey] = {
            "count": len(recs),
            "avg_iterations": round(sum(iters) / len(iters), 2),
            "total_findings": sum(findings),
        }

    releases_counted, lead_time_median = collect_git_dora(project_dir, cutoff)
    incidents_counted, release_caused, mttr_median = collect_incidents(project_dir, cutoff)
    deploy_freq = round(releases_counted / (window_days / 7.0), 2) if releases_counted else 0.0
    cfr = round(release_caused / releases_counted, 4) if releases_counted > 0 else 0.0

    summary = {
        "window_days": window_days,
        "total_tasks": total_tasks,
        "malformed_lines": malformed_lines,
        "per_tier": per_tier,
        "dora": {
            "releases_counted": releases_counted,
            "deployment_frequency_per_week": deploy_freq,
            "lead_time_hours_median": lead_time_median,
            "incidents_counted": incidents_counted,
            "change_failure_rate": cfr,
            "mttr_hours_median": mttr_median,
        },
        "usage": summarize_usage([rec for recs in tiers_raw.values() for rec in recs]),
    }

    if args.as_json:
        print(json.dumps(summary, indent=2))
    else:
        print(f"AI-Workflow Metrics (last {window_days}d): tasks={total_tasks}, malformed={malformed_lines}")
        for tkey, stats in per_tier.items():
            print(f"  {tkey}: count={stats['count']}, avg_iter={stats['avg_iterations']}, findings={stats['total_findings']}")
        d = summary["dora"]
        print(
            f"DORA: releases={d['releases_counted']} ({d['deployment_frequency_per_week']}/wk), "
            f"lead_time_h={d['lead_time_hours_median']}, incidents={d['incidents_counted']}, "
            f"cfr={d['change_failure_rate']}, mttr_h={d['mttr_hours_median']}"
        )
        for u in summary["usage"]:
            counts = ", ".join(f"{f.removesuffix('_tokens')}={u[f]}" for f in TOKEN_FIELDS)
            print(
                f"  usage {u['agent'] or '-'}/{u['model'] or '-'} effort={u['effort'] or '-'} "
                f"prompt={u['prompt_id'] or '-'}: runs={u['runs']}, failed={u['failed_runs']}, "
                f"quota={u['quota_failures']}, with_usage={u['runs_with_usage']}, tokens: {counts}"
            )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
