#!/usr/bin/env python3
"""Stop hook for Claude Code and Antigravity: ask for due reviews and save closures to Engram (Specs 021 and 022).

Never calls a model or the network, and fails open: any unexpected error lets the agent stop.
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import sys
import time
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent))
import engram_sync  # noqa: E402
import review_runner as rr  # noqa: E402

MARKER_DAYS = 30
OUTAGE_PAUSE = 3600  # seconds without asking again after an attempt that ended without a verdict
# Each option matches exactly one branch, so a long option list cannot backtrack exponentially.
GIT_COMMIT_RE = re.compile(r"\bgit(?:\s+-[cC]\s+\S+|\s+--\w[\w-]*(?:=\S+)?|\s+-(?![cC]\s)\w+)*\s+commit\b")
ENGRAM_SAVE_RE = re.compile(r"\bengram\s+save\b")


def warn(message: str) -> None:
    print(f"WARN: review gate: {message}", file=sys.stderr)


def read_owner(spec: rr.Spec) -> dict[str, Any]:
    """Return the session that last edited the spec (written by pre-tool-guard.py), or an empty dict."""
    try:
        data = json.loads((spec.state / "session-owner.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def expected_reviewer(spec: rr.Spec, agent: str) -> str:
    """Return the reviewer from the vendor that did not write the content. Without an author, agent is the author."""
    author = spec.author_agent
    if not author:
        return rr.OPPOSITE[agent]
    if author not in rr.OPPOSITE:
        raise rr.ReviewError(f"Author Agent in handoff.md must be claude or antigravity, not {author!r}")
    owner = read_owner(spec).get("agent")
    if owner and owner != author:
        warn(f"{spec.slug}: Author Agent is {author}, but {owner} last edited the spec; update handoff.md if it is stale")
    return rr.OPPOSITE[author]


def review_due(spec: rr.Spec, kind: str, reviewer: str) -> bool:
    """Return whether the current content has no receipt from reviewer. Raises ReviewError when it cannot be reviewed."""
    current = rr.content_hash(spec, kind)  # first, so a spec that cannot be reviewed is skipped, not blocked
    receipt, _ = rr.read_receipt(spec, kind)
    return receipt is None or receipt.reviewer != reviewer or receipt.content_sha256 != current


def audit_passed(spec: rr.Spec) -> bool:
    """Use the local receipt, or the verdict of the last attempt in handoff.md (for example, in a new clone).

    Either reviewer counts, so a finished spec does not reopen when the other agent works in the repository.
    """
    receipt, _ = rr.read_receipt(spec, "audit")
    if receipt is not None:
        return receipt.verdict == "PASS"
    rows = spec.table_rows("audit")
    last = max((number for number, _ in rows), default=0)
    return any(number == last and cells[-1] == "PASS" for number, cells in rows)


def block_reason(spec: rr.Spec, agent: str) -> str:
    """Return why the agent should continue with this spec, or an empty string."""
    stage = (spec.status, spec.phase)
    if stage == ("Draft", "Challenge"):
        kind = "challenge"
    elif stage in (("Approved", "Verify"), ("Approved", "Complete")):
        kind = "audit"
    else:
        return ""
    if not spec.tier:
        raise rr.ReviewError("the Tier line must name exactly one of Tier 2 or Tier 3")
    if kind == "challenge" and spec.tier != "3":
        return ""
    if rr.is_locked(spec, kind):
        return ""
    if spec.phase == "Complete" and audit_passed(spec):
        return ""
    receipt, _ = rr.read_receipt(spec, kind)
    if receipt and receipt.failed_rounds >= rr.MAX_FAILED_ROUNDS:
        raise rr.ReviewError(f"{kind} round limit reached; the human decides how to proceed")
    reviewer = expected_reviewer(spec, agent)
    if spec.phase == "Complete":
        return (
            f"Spec {spec.slug} is marked Complete, but its {reviewer.capitalize()} audit has not passed. Set Current Phase to Verify "
            f"in specs/{spec.slug}/handoff.md, fix any findings, and finish the audit."
        )
    if not review_due(spec, kind, reviewer):
        return ""
    failure = rr.failure_marker(spec, kind)
    if failure.exists() and 0 <= time.time() - failure.stat().st_mtime < OUTAGE_PAUSE:
        raise rr.ReviewError(f"the last {kind} attempt ended without a verdict; not asking again for up to one hour")
    if kind == "challenge":
        return (
            f"Spec {spec.slug} is ready for its Spec-Challenge and has no review of its current content. Run "
            f"`ai-workflow review challenge {spec.slug} --reviewer {reviewer}` from the repository (it can take several "
            "minutes; run it in the background). Then address the findings and report the verdict. Do not change Status: approval is human."
        )
    return (
        f"Spec {spec.slug} is in Verify and its current changes have no {reviewer.capitalize()} audit. Run the "
        "project's verification commands, save their output to a file created with `mktemp` outside the repository, and run "
        f"`ai-workflow review audit {spec.slug} --evidence <file> --reviewer {reviewer}` (it can take several minutes; "
        "run it in the background). Then address the findings and report the verdict."
    )


def section(text: str, title: str) -> str:
    """Return the body of the first level-2 section whose heading contains title."""
    for part in re.split(r"^## ", text, flags=re.MULTILINE)[1:]:
        heading, _, body = part.partition("\n")
        if title in heading:
            return body.split("\n---")[0].strip()
    return ""


def save_closure(spec: rr.Spec, deadline: float) -> bool:
    """Save the finished spec once. Returns True only when it was saved now."""
    marker = spec.state / "closure.saved"
    if (spec.status, spec.phase) != ("Approved", "Complete") or marker.exists() or not engram_sync.enabled():
        return False
    receipt, _ = rr.read_receipt(spec, "audit")
    if receipt is None or receipt.verdict != "PASS":
        return False
    objective = section(spec.spec_text, "Objective") or section(spec.spec_text, "")
    rows = [line for line in section(spec.handoff_text, "Durable Decisions").splitlines() if line.startswith("|")]
    decisions = [row for row in rows[2:] if re.search(r"[A-Za-z]{3}", row.replace("<date>", ""))]
    content = f"**What**: Completed spec {spec.slug}; {receipt.reviewer.capitalize()} audit PASS.\n**Why**: {objective[:4000]}\n"
    content += f"**Where**: specs/{spec.slug}/\n"
    if decisions:
        content += "**Learned**: Durable decisions:\n" + "\n".join(decisions)
    if not engram_sync.save(spec.repo.top, f"sdlc/{spec.slug}/closure", f"{spec.slug}: completed", content, deadline):
        return False
    marker.touch(mode=0o600)
    return True


def save_closures(specs: list[rr.Spec]) -> bool:
    """Save every pending closure within one budget. Returns whether any was saved."""
    deadline = time.monotonic() + engram_sync.DEFAULT_BUDGET
    saved = False
    for spec in specs:
        try:
            saved = save_closure(spec, deadline) or saved
        except Exception as exc:  # one broken spec must not hide the others
            warn(f"closure of {spec.slug} skipped: {exc}")
    return saved


def unsaved_commit(transcript: Path) -> bool:
    """Return whether the last successful `git commit` has no later attempt to save to Engram.

    The transcript format is internal to Claude Code: unknown lines are ignored.
    """
    pending: dict[str, bool] = {}
    unsaved = False
    with transcript.open(encoding="utf-8", errors="replace") as fh:
        for line in fh:
            if "tool_use" not in line and "tool_result" not in line:
                continue
            try:
                blocks = json.loads(line)["message"]["content"]
            except (ValueError, KeyError, TypeError):
                continue
            for block in blocks if isinstance(blocks, list) else []:
                if not isinstance(block, dict):
                    continue
                if block.get("type") == "tool_use":
                    name, tool_input = str(block.get("name")), block.get("input")
                    command = str(tool_input.get("command", "")) if isinstance(tool_input, dict) else ""
                    if name.endswith(("mem_save", "mem_session_summary")) or ENGRAM_SAVE_RE.search(command):
                        unsaved = False
                        pending.clear()
                    elif name == "Bash" and GIT_COMMIT_RE.search(command):
                        pending[str(block.get("id"))] = True
                elif block.get("type") == "tool_result" and pending.pop(str(block.get("tool_use_id")), False):
                    unsaved = unsaved or not block.get("is_error")
    return unsaved


def is_workflow_repo(top: Path) -> bool:
    agents = top / "AGENTS.md"
    return (top / ".ai-workflow.yml").is_file() or (
        agents.is_file() and "## High-Risk Surfaces" in agents.read_text(encoding="utf-8", errors="ignore")
    )


def memory_reminder(repo: rr.Repo, payload: dict[str, Any]) -> str:
    """Ask once per session to save what was learned when commits were made without saving."""
    session, transcript = payload.get("session_id"), payload.get("transcript_path")
    if not (session and transcript and engram_sync.enabled() and is_workflow_repo(repo.top)):
        return ""
    markers = repo.state / "sessions"
    marker = markers / hashlib.sha256(str(session).encode()).hexdigest()
    try:
        if marker.exists() or not unsaved_commit(Path(str(transcript))):
            return ""
        markers.mkdir(parents=True, exist_ok=True)
        marker.touch(mode=0o600)
        for old in markers.iterdir():
            if old.stat().st_mtime < time.time() - MARKER_DAYS * 86400:
                old.unlink(missing_ok=True)
    except OSError as exc:
        warn(f"memory reminder skipped: {exc.__class__.__name__}")
        return ""
    return (
        "This session made commits but saved nothing to Engram. If there are durable decisions, fixes with a root "
        "cause, or discoveries, save them with mem_save for this project. If there are none, finish. If the save is "
        "blocked or denied, tell the user and finish; do not retry or use another route."
    )


def load_gated_specs(repo: rr.Repo) -> list[rr.Spec]:
    specs = []
    for path in sorted((repo.top / "specs").glob("*/spec.md")):
        slug = path.parent.name
        try:
            if rr.first_word(rr.header_field(path.read_text(encoding="utf-8"), "Review Gate")) == "auto":
                if slug != "_template":
                    specs.append(rr.Spec.load(repo, slug))
        except (rr.ReviewError, OSError, ValueError) as exc:
            warn(f"skipped {slug}: {exc}")
    return specs


def working_directory(payload: dict[str, Any]) -> Path:
    paths = payload.get("workspacePaths")
    candidates = [payload.get("cwd"), *(paths if isinstance(paths, list) else [])]
    return Path(next((path for path in candidates if path and isinstance(path, str)), os.getcwd()))


def evaluate(payload: dict[str, Any], agent: str) -> str:
    """Return the reason to keep the agent working, or an empty string."""
    if agent == "antigravity" and (
        payload.get("terminationReason") not in (None, "", "NO_TOOL_CALL") or payload.get("fullyIdle") is False
    ):
        return ""  # Antigravity only accepts a block when the model ended its own turn
    if payload.get("continuationActive" if agent == "antigravity" else "stop_hook_active"):
        return ""
    try:
        repo = rr.Repo.find(working_directory(payload))
    except rr.ReviewError:
        return ""
    specs = load_gated_specs(repo)
    for spec in specs:
        try:
            reason = block_reason(spec, agent)
        except Exception as exc:  # one broken spec must not hide the others
            warn(f"skipped {spec.slug}: {exc}")
            continue
        if reason:
            return reason
    if save_closures(specs) or agent != "claude":  # the reminder reads Claude Code's transcript format
        return ""
    return memory_reminder(repo, payload)


def parse_agent(argv: list[str]) -> str:
    """Return the agent, or "" when it is not valid. argparse would exit 2, which Claude Code reads as "keep working"."""
    if not argv:
        return "claude"
    values = argv[1:] if argv[0] == "--agent" else [argv[0].removeprefix("--agent=")]
    return values[0] if len(values) == 1 and values[0] in rr.OPPOSITE else ""


def read_and_evaluate(agent: str) -> str:
    if os.environ.get("AI_WORKFLOW_DELEGATED") == "1":
        return ""
    if os.environ.get("AI_WORKFLOW_REVIEW_GATE", "on").strip().lower() == "off":
        return ""
    try:
        payload = json.load(sys.stdin)
        return evaluate(payload, agent) if isinstance(payload, dict) else ""
    except Exception as exc:  # fail-open by contract: a gate error must never trap the session
        warn(f"{exc.__class__.__name__}: {exc}")
        return ""


def main(argv: list[str]) -> int:
    agent = parse_agent(argv)
    if not agent:
        warn(f"expected --agent claude or --agent antigravity, got: {' '.join(argv)}")
        return 0
    reason = read_and_evaluate(agent)
    if agent == "antigravity":  # strict output: no other keys, and always a decision
        print(json.dumps({"decision": "continue", "reason": reason}) if reason else '{"decision":""}')
    elif reason:
        print(json.dumps({"decision": "block", "reason": reason}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
