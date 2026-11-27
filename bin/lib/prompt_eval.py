#!/usr/bin/env python3
"""Golden-set prompt evaluation runner and regression detector for AI-Workflow."""

from __future__ import annotations

import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

import yaml

PROMPT_ID_RE = re.compile(r"^[a-z0-9_-]+/[a-z0-9_-]+$")
EVAL_SCORE_RE = re.compile(r"\beval=(\d+)/(\d+)\b")
REQUIRED_CASE_KEYS = {"id", "input", "expected_findings", "must_not_miss"}


def parse_eval_ratio(metric_delta: Any) -> float | None:
    if not isinstance(metric_delta, str):
        return None
    m = EVAL_SCORE_RE.search(metric_delta)
    if not m:
        return None
    passed, total = int(m.group(1)), int(m.group(2))
    if total <= 0:
        return None
    return passed / total


def load_prompt_frontmatter(pfile: Path) -> tuple[dict[str, Any], str]:
    raw = pfile.read_text(encoding="utf-8")
    lines = raw.splitlines()
    end_idx = next((i for i in range(1, len(lines)) if lines[i].strip() == "---"), None)
    if not lines or lines[0].strip() != "---" or end_idx is None:
        raise ValueError("invalid frontmatter")
    meta = yaml.safe_load("\n".join(lines[1:end_idx])) or {}
    if not isinstance(meta, dict):
        raise ValueError("frontmatter must be a mapping")
    body = "\n".join(lines[end_idx + 1 :])
    return meta, body


def load_golden_cases(efile: Path) -> list[dict[str, Any]]:
    cases: list[dict[str, Any]] = []
    raw_lines = [ln for ln in efile.read_text(encoding="utf-8").splitlines() if ln.strip()]
    if not raw_lines:
        raise ValueError(f"{efile.name}: golden set is empty")
    seen_ids: set[str] = set()
    for idx, line in enumerate(raw_lines, start=1):
        try:
            obj = json.loads(line)
        except json.JSONDecodeError as exc:
            raise ValueError(f"{efile.name}:{idx}: invalid JSON ({exc})") from exc
        if not isinstance(obj, dict):
            raise ValueError(f"{efile.name}:{idx}: must be a JSON object")
        missing = REQUIRED_CASE_KEYS - set(obj.keys())
        if missing:
            raise ValueError(f"{efile.name}:{idx}: missing keys {sorted(missing)}")
        cid = obj["id"]
        if not isinstance(cid, str) or not cid.strip():
            raise ValueError(f"{efile.name}:{idx}: id must be a non-empty string")
        if cid in seen_ids:
            raise ValueError(f"{efile.name}:{idx}: duplicate id '{cid}'")
        seen_ids.add(cid)
        if not isinstance(obj["input"], str) or not obj["input"].strip():
            raise ValueError(f"{efile.name}:{idx}: input must be a non-empty string")
        for key in ("expected_findings", "must_not_miss"):
            val = obj[key]
            if not isinstance(val, list) or not val or not all(isinstance(x, str) and x.strip() for x in val):
                raise ValueError(f"{efile.name}:{idx}: {key} must be a non-empty list of strings")
        cases.append(obj)
    return cases


def latest_accepted_ratio(meta: dict[str, Any]) -> tuple[str | None, float | None]:
    versions = meta.get("versions") or []
    accepted = [v for v in versions if isinstance(v, dict) and v.get("status") == "accepted"]
    for entry in reversed(accepted):
        ratio = parse_eval_ratio(entry.get("metric_delta"))
        if ratio is not None:
            return str(entry.get("version")), ratio
    return None, None


def run_case(cmd_parts: list[str], case_input: str) -> str:
    res = subprocess.run(
        cmd_parts,
        input=case_input,
        capture_output=True,
        text=True,
        timeout=120,
        check=False,
    )
    if res.returncode != 0:
        err_msg = (res.stderr or "").strip()[:200]
        raise RuntimeError(f"runner exited {res.returncode}: {err_msg}")
    return res.stdout or ""


def main(argv: list[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    prompt_id = ""
    dry_run = False
    record = False
    runner_cmd = ""

    i = 0
    while i < len(args):
        tok = args[i]
        if tok == "--dry-run":
            dry_run = True
            i += 1
        elif tok == "--record":
            record = True
            i += 1
        elif tok == "--runner-cmd":
            if i + 1 >= len(args):
                print("USAGE_ERROR: --runner-cmd requires a command string", file=sys.stderr)
                return 2
            runner_cmd = args[i + 1]
            i += 2
        elif tok.startswith("--runner-cmd="):
            runner_cmd = tok.split("=", 1)[1]
            i += 1
        elif tok.startswith("-"):
            print(f"USAGE_ERROR: unknown option '{tok}'", file=sys.stderr)
            return 2
        else:
            if not prompt_id:
                prompt_id = tok
                i += 1
            else:
                print(f"USAGE_ERROR: unexpected argument '{tok}'", file=sys.stderr)
                return 2

    if not prompt_id:
        print("USAGE_ERROR: prompts eval requires <role/task>", file=sys.stderr)
        return 2

    if not PROMPT_ID_RE.fullmatch(prompt_id):
        print(f"PROMPT_NOT_FOUND: invalid prompt id '{prompt_id}'", file=sys.stderr)
        return 3

    default_root = Path(__file__).resolve().parent.parent.parent
    root = Path(os.environ.get("AI_WORKFLOW_ROOT", str(default_root)))
    prompts_dir = Path(os.environ.get("AI_WORKFLOW_PROMPTS_DIR", str(root / "prompts")))
    evals_dir = Path(os.environ.get("AI_WORKFLOW_EVALS_DIR", str(root / "evals" / "prompts")))

    pfile = prompts_dir / f"{prompt_id}.md"
    if not pfile.is_file():
        print(f"PROMPT_NOT_FOUND: {prompt_id}", file=sys.stderr)
        return 3

    efile = evals_dir / f"{prompt_id}.jsonl"
    if not efile.is_file():
        print(f"PROMPT_NOT_FOUND: missing golden set {efile}", file=sys.stderr)
        return 3

    try:
        meta, body = load_prompt_frontmatter(pfile)
    except Exception as exc:
        print(f"PROMPT_NOT_FOUND: {prompt_id} ({exc})", file=sys.stderr)
        return 3

    try:
        cases = load_golden_cases(efile)
    except ValueError as exc:
        print(f"EVAL_SCHEMA_ERROR: {exc}", file=sys.stderr)
        return 4

    active_ver = meta.get("pinned") or meta.get("current") or "unknown"
    if dry_run:
        print(f"DRY_RUN_OK: {prompt_id}@{active_ver} ({len(cases)} golden cases validated, 0 external calls)")
        return 0

    # Validate --record preconditions before invoking runner
    current_ver = meta.get("current")
    pinned_ver = meta.get("pinned")
    versions = meta.get("versions") or []
    current_entry = next((v for v in versions if isinstance(v, dict) and v.get("version") == current_ver), None)
    if record:
        if pinned_ver is not None and pinned_ver != current_ver:
            print(
                f"VERSION_STATE_INVALID: --record refused while pinned='{pinned_ver}' differs from current='{current_ver}'",
                file=sys.stderr,
            )
            return 9
        if current_entry is None or current_entry.get("status") != "pending_review":
            cur_status = current_entry.get("status") if isinstance(current_entry, dict) else "missing"
            print(
                f"VERSION_STATE_INVALID: --record requires current version '{current_ver}' to be pending_review (got '{cur_status}')",
                file=sys.stderr,
            )
            return 9

    if runner_cmd:
        try:
            cmd_parts = shlex.split(runner_cmd)
        except ValueError as exc:
            print(f"USAGE_ERROR: invalid --runner-cmd ({exc})", file=sys.stderr)
            return 2
        if not cmd_parts:
            print("USAGE_ERROR: empty --runner-cmd", file=sys.stderr)
            return 2
    else:
        delegate_bin = shutil.which("ai-delegate")
        if not delegate_bin:
            print("RUNNER_UNAVAILABLE: ai-delegate not found on PATH (pass --dry-run or --runner-cmd)", file=sys.stderr)
            return 5
        cmd_parts = [delegate_bin, "claude", "--prompt-id", prompt_id]

    passed_count = 0
    must_not_miss_failed = False
    for case in cases:
        try:
            stdout = run_case(cmd_parts, case["input"])
        except (OSError, subprocess.TimeoutExpired, RuntimeError) as exc:
            print(f"RUNNER_UNAVAILABLE: runner failed on case '{case['id']}': {exc}", file=sys.stderr)
            return 5
        lower_out = stdout.lower()
        exp_ok = all(tok.lower() in lower_out for tok in case["expected_findings"])
        mnm_ok = all(tok.lower() in lower_out for tok in case["must_not_miss"])
        if not mnm_ok:
            must_not_miss_failed = True
        if exp_ok and mnm_ok:
            passed_count += 1

    total = len(cases)
    score_token = f"eval={passed_count}/{total}" + (";mnm_fail" if must_not_miss_failed else "")
    ratio = passed_count / total

    if record and current_entry is not None:
        current_entry["metric_delta"] = score_token
        dumped = yaml.safe_dump(meta, sort_keys=False, allow_unicode=True).rstrip("\n")
        content = f"---\n{dumped}\n---\n{body}\n"
        fd, tmp_name = tempfile.mkstemp(dir=str(pfile.parent), prefix=".prompt-eval-")
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as fh:
                fh.write(content)
            os.replace(tmp_name, pfile)
        except Exception:
            if os.path.exists(tmp_name):
                os.unlink(tmp_name)
            raise

    baseline_ver, baseline_ratio = latest_accepted_ratio(meta)
    regressed = must_not_miss_failed or (baseline_ratio is not None and ratio < baseline_ratio)

    if regressed:
        reason = "must_not_miss failed" if must_not_miss_failed else f"ratio {ratio:.2f} < {baseline_ver} baseline {baseline_ratio:.2f}"
        print(f"REGRESSION_DETECTED: {prompt_id}@{current_ver} {score_token} ({reason})")
        return 8

    print(f"EVAL_PASS: {prompt_id}@{current_ver} {score_token}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
