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
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent))
import engram_sync  # noqa: E402
import review_runner as rr  # noqa: E402

MARKER_DAYS = 30
MAX_CONTINUATIONS_PER_TURN = 8
PAUSE = "If the user asked you to pause or asked about something else, answer and stop instead."
# A separator must follow the ID, so prose headings such as "### Notes for v2 users" are not tasks.
TASK_RE = re.compile(r"###\s+`?([A-Za-z][A-Za-z0-9._-]*[0-9][A-Za-z0-9._-]*)`?(?:\s*[:.\-\u2013\u2014]|\s*$)")
TASK_LIKE_RE = re.compile(r"###\s+`?(?:[A-Za-z]+[0-9]|Task\s+[0-9])", re.IGNORECASE)
DONE_WORDS = ("done", "complete", "completed", "skipped")
OUTAGE_PAUSE = 3600  # seconds without asking again after an attempt that ended without a verdict
# Each option matches exactly one branch, so a long option list cannot backtrack exponentially.
GIT_COMMIT_RE = re.compile(r"\bgit(?:\s+-[cC]\s+\S+|\s+--\w[\w-]*(?:=\S+)?|\s+-(?![cC]\s)\w+)*\s+commit\b")
ENGRAM_SAVE_RE = re.compile(r"\b(?:engram\s+save|ai-workflow\s+memory\s+save)\b")


def warn(message: str) -> None:
    print(f"WARN: review gate: {message}", file=sys.stderr)


def sha256(text: str) -> str:
    return hashlib.sha256(text.encode()).hexdigest()


@dataclass(frozen=True)
class Gate:
    """A reason to keep working. The fingerprint changes only when the agent makes progress."""

    slug: str
    key: str
    state: str
    reason: str

    @property
    def is_build(self) -> bool:
        return self.key in ("build", "build-to-verify")

    @property
    def fingerprint(self) -> str:
        return f"{self.slug}:{self.key}:{self.state}"


def prune(directory: Path) -> None:
    for old in directory.iterdir():
        if old.stat().st_mtime < time.time() - MARKER_DAYS * 86400:
            old.unlink(missing_ok=True)


class Progress:
    """What this session was last asked to do, so that a stop without progress is never blocked twice."""

    def __init__(self, repo: rr.Repo, session: str, continuing: bool) -> None:
        self.directory = repo.state / "gate-state"
        self.path = self.directory / f"{sha256(session)}.json" if session else None
        self.continuing = continuing
        self.count = 0
        self.last_fp = self.last_build_fp = ""
        self.readable = self.load()
        if not continuing and (self.count or self.last_fp):
            self.count, self.last_fp = 0, ""  # last_build_fp survives, so a pause is not interrupted again
            self.save()

    def load(self) -> bool:
        """Return whether the state is usable. A session that was never blocked has no file and starts empty."""
        if self.path is None:
            return False
        try:
            data = json.loads(self.path.read_text(encoding="utf-8"))
            count, last_fp, last_build_fp = data["count"], data["last_fp"] or "", data["last_build_fp"] or ""
            if type(count) is not int or not isinstance(last_fp, str) or not isinstance(last_build_fp, str):
                return False
        except FileNotFoundError:
            return True
        except (OSError, ValueError, KeyError, TypeError):
            return False
        self.count, self.last_fp, self.last_build_fp = count, last_fp, last_build_fp
        return True

    def save(self) -> bool:
        if self.path is None:
            return False
        data = {"count": self.count, "last_fp": self.last_fp or None, "last_build_fp": self.last_build_fp or None}
        try:
            self.directory.mkdir(mode=0o700, parents=True, exist_ok=True)
            rr.atomic_write(self.path, json.dumps(data).encode())
            prune(self.directory)
        except OSError as exc:
            warn(f"session state was not saved: {exc.__class__.__name__}")
            return False
        return True

    def can_block(self) -> bool:
        return not self.continuing or (self.readable and self.count < MAX_CONTINUATIONS_PER_TURN)

    def block(self, fingerprint: str, is_build: bool = False) -> bool:
        """Record the request and return whether the stop may be blocked with it."""
        if not self.can_block() or fingerprint == (self.last_build_fp if is_build else self.last_fp):
            return False
        if is_build:
            self.last_build_fp = fingerprint
        else:
            self.last_fp = fingerprint
        self.count += 1
        # Without saved state a continuation could loop, so only the first request of a turn may go ahead.
        return self.save() or not self.continuing


@dataclass
class Tasks:
    pending: list[str] = field(default_factory=list)  # the agent can work on these
    blocked: list[str] = field(default_factory=list)
    total: int = 0
    unparsed: int = 0


def task_field(body: str, name: str) -> str | None:
    match = re.search(rf"^\s*- \*\*{name}:\*\*(.*)$", body, re.MULTILINE)
    return match.group(1).replace("`", "").strip().lower() if match else None


def classify(status: str) -> str:
    if "[x]" in status:
        return "done"
    if "[!]" in status:
        return "blocked"
    match = re.match(r"(?:\[ \]\s*)?([a-z]+)", status)
    word = match.group(1) if match else ""
    return "done" if word in DONE_WORDS else "blocked" if word == "blocked" else "pending"


def parse_tasks(spec: rr.Spec) -> Tasks:
    tasks = Tasks()
    task_like = False
    for part in re.split(r"^(?=#{1,3}\s)", spec.tasks_text, flags=re.MULTILINE):
        heading, _, body = part.partition("\n")
        match = TASK_RE.match(heading)
        if not match and not TASK_LIKE_RE.match(heading):
            continue
        task_like = True
        status = task_field(body, "Status")
        if not match or status is None:
            tasks.unparsed += 1
            warn(f"{spec.slug}: cannot read the task {heading.strip()!r}; it needs an ID such as T1 and a Status line")
            continue
        tasks.total += 1
        route = (task_field(body, "Route") or "").split()
        if route and route[0].strip("*.,;:()") == "human-only":
            continue
        state = classify(status)
        if state != "done":
            (tasks.pending if state == "pending" else tasks.blocked).append(match.group(1))
    if not task_like:  # a plain checklist
        found = re.search(r"^## [^\n]*Task Breakdown[^\n]*\n(.*?)(?=^## |\Z)", spec.tasks_text, re.MULTILINE | re.DOTALL)
        for mark, text in re.findall(r"^- \[([ xX])\] (.*)$", found.group(1) if found else spec.tasks_text, re.MULTILINE):
            tasks.total += 1
            if mark == " ":
                tasks.pending.append(text.strip()[:60])
    return tasks


def read_owner(spec: rr.Spec) -> dict[str, Any]:
    """Return the session that last edited the spec (written by pre-tool-guard.py), or an empty dict."""
    try:
        data = json.loads((spec.state / "session-owner.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def owns(spec: rr.Spec, agent: str, session: str) -> bool:
    owner = read_owner(spec)
    return bool(session) and owner.get("agent") == agent and owner.get("session_sha256") == sha256(session)


def check_author(spec: rr.Spec) -> None:
    """Raise when Author Agent is not valid, and warn when it looks stale. An unset author is allowed."""
    author = spec.author_agent
    if not author:
        return
    if author not in rr.OPPOSITE:
        raise rr.ReviewError(f"Author Agent in handoff.md must be claude or antigravity, not {author!r}")
    owner = read_owner(spec).get("agent")
    if owner and owner != author:
        warn(f"{spec.slug}: Author Agent is {author}, but {owner} last edited the spec; update handoff.md if it is stale")


def warn_unconfirmed(spec: rr.Spec, receipt: rr.Receipt | None) -> None:
    if receipt and receipt.verdict == "PASS" and rr.vendor_status(spec, "audit", receipt) == rr.UNCONFIRMED:
        warn(
            f"{spec.slug}: the audit passed, but its reviewer is from the author's own vendor; the human must confirm it "
            f"with `{rr.confirm_command(spec)}`"
        )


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


def build_gate(spec: rr.Spec) -> Gate | None:
    """Ask for the next task, or for the audit once the agent's tasks are done."""
    tasks = parse_tasks(spec)
    if not tasks.total:
        warn(f"{spec.slug}: no readable tasks in tasks.md; the Build gate is off")
        return None
    head = rr.run_git(spec.repo.top, "rev-parse", "HEAD").decode().strip()
    if tasks.pending:
        shown = ", ".join(tasks.pending[:12])
        return Gate(
            spec.slug,
            "build",
            sha256("\n".join([*tasks.pending, head])),
            f"Spec {spec.slug} is approved and in Build with pending tasks: {shown}. Continue with the next one, and "
            "commit each finished slice locally without pausing between tasks. Update its Status in "
            f"specs/{spec.slug}/tasks.md; mark it blocked when only the user can unblock it. {PAUSE}",
        )
    if tasks.blocked:
        warn(f"{spec.slug}: blocked tasks need the user: {', '.join(tasks.blocked)}")
        return None
    if tasks.unparsed:
        return None
    return Gate(
        spec.slug,
        "build-to-verify",
        head,
        f"Every task of spec {spec.slug} that an agent can do is finished. Commit the final tasks.md, run "
        f"`ai-workflow spec phase {spec.slug} Verify`, and get the audit with `--reviewer auto`. "
        f"{PAUSE}",
    )


def fix_gate(spec: rr.Spec, kind: str, receipt: rr.Receipt) -> Gate:
    """Ask for the fixes after a review that did not pass."""
    if kind == "challenge":
        work = "Do not change Status: approval is human. Address its findings in spec.md and tasks.md, and re-run the challenge"
    else:
        work = "Fix its findings, run the verification commands again, and re-run the audit with the new evidence"
    return Gate(
        spec.slug,
        f"{kind}-fix",
        f"{receipt.content_sha256}:{receipt.round}",
        f"The last {kind} of spec {spec.slug} returned {receipt.verdict} (failed round {receipt.failed_rounds} of "
        f"{rr.MAX_FAILED_ROUNDS}). {work} with `--reviewer auto` until it returns {rr.PASSING[kind]}. "
        f"{PAUSE}",
    )


def due_gate(spec: rr.Spec, agent: str, session: str) -> Gate | None:
    """Return what the agent should still do for this spec, if anything."""
    stage = (spec.status, spec.phase)
    if stage == ("Approved", "Build") and not owns(spec, agent, session):
        return None  # before any warning: other sessions are not disturbed
    if stage == ("Draft", "Challenge"):
        kind = "challenge"
    elif stage in (("Approved", "Verify"), ("Approved", "Complete")):
        kind = "audit"
    elif stage != ("Approved", "Build"):
        return None
    if not spec.tier:
        raise rr.ReviewError("the Tier line must name exactly one of Tier 2 or Tier 3")
    if spec.phase == "Build":
        return build_gate(spec)
    if kind == "challenge" and spec.tier != "3":
        return None
    if rr.is_locked(spec, kind):
        return None
    receipt, _ = rr.read_receipt(spec, kind)
    if spec.phase == "Complete" and audit_passed(spec):
        warn_unconfirmed(spec, receipt)
        return None
    if receipt and receipt.failed_rounds >= rr.MAX_FAILED_ROUNDS:
        raise rr.ReviewError(f"{kind} round limit reached; the human decides how to proceed")
    check_author(spec)
    if spec.phase == "Complete":
        return Gate(
            spec.slug,
            "complete-unverified",
            spec.slug,
            f"Spec {spec.slug} is marked Complete, but its audit has not passed. Set Current Phase to Verify "
            f"in specs/{spec.slug}/handoff.md, fix any findings, and finish the audit with `--reviewer auto`.",
        )
    current = rr.content_hash(spec, kind)
    if receipt and receipt.content_sha256 == current:  # from either vendor
        if receipt.verdict == rr.PASSING[kind]:
            warn_unconfirmed(spec, receipt)
            return None
        return fix_gate(spec, kind, receipt) if owns(spec, agent, session) else None
    failure = rr.failure_marker(spec, kind)
    if failure.exists() and 0 <= time.time() - failure.stat().st_mtime < OUTAGE_PAUSE:
        raise rr.ReviewError(f"the last {kind} attempt ended without a verdict; not asking again for up to one hour")
    if kind == "challenge":
        return Gate(
            spec.slug,
            "challenge-run",
            current,
            f"Spec {spec.slug} is ready for its Spec-Challenge and has no review of its current content. Run "
            f"`ai-workflow review challenge {spec.slug} --reviewer auto` from the repository (it can take several "
            "minutes; run it in the background). Then address the findings and re-run it until READY. Do not change Status: approval is human.",
        )
    return Gate(
        spec.slug,
        "audit-run",
        current,
        f"Spec {spec.slug} is in Verify and its current changes have no audit. Run "
        f"`ai-workflow review audit {spec.slug} --run-verify --reviewer auto` (it can take several minutes; run it "
        "in the background). If the project's commands cannot run in this checkout, add or use `--evidence <file>` with "
        "their output in a file created with `mktemp` outside the repository. Then address the findings and re-run it until PASS.",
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
    if receipt is None or receipt.verdict != "PASS" or rr.vendor_status(spec, "audit", receipt) == rr.UNCONFIRMED:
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
    """Return whether the last successful `git commit` was issued after the last successful save to Engram.

    Calls are numbered by their first `tool_use`, and only their first `tool_result` counts: later records with the
    same id are replays. The transcript format is internal to Claude Code: unknown lines and invalid ids are ignored.
    """
    seen: set[str] = set()
    waiting: dict[str, tuple[str, int]] = {}
    last = {"commit": 0, "save": 0}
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
                    call_id = block.get("id")
                    if not isinstance(call_id, str) or not call_id or call_id in seen:
                        continue
                    name, tool_input = str(block.get("name")), block.get("input")
                    command = str(tool_input.get("command", "")) if isinstance(tool_input, dict) else ""
                    if name.endswith(("mem_save", "mem_session_summary")) or ENGRAM_SAVE_RE.search(command):
                        kind = "save"
                    elif name == "Bash" and GIT_COMMIT_RE.search(command):
                        kind = "commit"
                    else:
                        continue
                    seen.add(call_id)
                    waiting[call_id] = (kind, len(seen))
                elif block.get("type") == "tool_result":
                    call_id = block.get("tool_use_id")
                    if not isinstance(call_id, str) or call_id not in waiting:
                        continue
                    kind, number = waiting.pop(call_id)
                    if not block.get("is_error"):
                        last[kind] = max(last[kind], number)
    return last["commit"] > last["save"]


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
    marker = markers / sha256(str(session))
    try:
        if marker.exists() or not unsaved_commit(Path(str(transcript))):
            return ""
        markers.mkdir(parents=True, exist_ok=True)
        marker.touch(mode=0o600)
        prune(markers)
    except OSError as exc:
        warn(f"memory reminder skipped: {exc.__class__.__name__}")
        return ""
    return (
        "This session made commits but saved nothing to Engram. If there are durable decisions, fixes with a root "
        "cause, or discoveries, save them with mem_save for this project. If there are none, finish. If auto mode "
        "refuses mem_save because a hook changed its input, run `ai-workflow memory save --topic <key> --title <title> "
        "--type <type>` once with the content on stdin. If that also fails or a save is denied, tell the user and "
        "finish; do not retry or use another route."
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


def first_gate(specs: list[rr.Spec], agent: str, session: str) -> Gate | None:
    for spec in specs:
        try:
            gate = due_gate(spec, agent, session)
        except Exception as exc:  # one broken spec must not hide the others
            warn(f"skipped {spec.slug}: {exc}")
            continue
        if gate:
            return gate
    return None


def evaluate(payload: dict[str, Any], agent: str) -> str:
    """Return the reason to keep the agent working, or an empty string."""
    if agent == "antigravity" and (
        payload.get("terminationReason") not in (None, "", "NO_TOOL_CALL") or payload.get("fullyIdle") is False
    ):
        return ""  # Antigravity only accepts a block when the model ended its own turn
    continuing = bool(payload.get("continuationActive" if agent == "antigravity" else "stop_hook_active"))
    try:
        repo = rr.Repo.find(working_directory(payload))
    except rr.ReviewError:
        return ""
    session = str(payload.get("conversationId") or payload.get("session_id") or "")
    specs = load_gated_specs(repo)
    progress = Progress(repo, session, continuing)
    gate = first_gate(specs, agent, session) if progress.can_block() else None
    if gate and progress.block(gate.fingerprint, gate.is_build):
        return gate.reason
    if save_closures(specs) or agent != "claude":  # the reminder reads Claude Code's transcript format
        return ""
    reason = memory_reminder(repo, payload) if progress.can_block() else ""
    return reason if reason and progress.block(f"_session:memory-reminder:{session}") else ""


def parse_agent(argv: list[str]) -> str:
    """Return the agent, or "" when it is not valid. argparse would exit 2, which Claude Code reads as "keep working"."""
    if not argv:
        return "claude"
    if len(argv) == 1 and argv[0].startswith("--agent="):
        value = argv[0].removeprefix("--agent=")
    elif len(argv) == 2 and argv[0] == "--agent":
        value = argv[1]
    else:
        return ""
    return value if value in rr.OPPOSITE else ""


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
