#!/usr/bin/env python3
"""Review runner with content-bound receipts, structured verdicts and reviewer failover (Specs 021, 022, 026, 031 and 032)."""

from __future__ import annotations

import argparse
import contextlib
import fcntl
import hashlib
import json
import os
import re
import shutil
import signal
import sqlite3
import stat
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable, Iterator

sys.path.insert(0, str(Path(__file__).resolve().parent))
import engram_sync  # noqa: E402
from secret_scan import scan_text  # noqa: E402

BIN = Path(__file__).resolve().parent.parent
PROMPTS = {"challenge": "architect/spec-challenge", "audit": "reviewer/adversarial-diff-review"}
ADJUDICATION_PROMPT = "reviewer/finding-adjudication"
GENERAL, ADJUDICATION = "general", "adjudication"  # the names of the parts that are not specialists
MAX_SPECIALISTS = 2
PART_NAME_RE = re.compile(r"[a-z][a-z0-9-]*")  # also the ID of a specialist
KINDS = ("challenge", "audit")
PASSING = {"challenge": "READY", "audit": "PASS"}
VERDICTS = {"challenge": ("READY", "NOT_READY"), "audit": ("PASS", "FAIL")}
REVIEWERS = {"gemini": "gemini", "agy": "gemini", "claude": "claude"}  # accepted name -> reviewer
OPPOSITE = {"claude": "gemini", "antigravity": "claude"}  # authoring agent -> reviewer from the other vendor
AUTO = "auto"  # prefer the other vendor, and switch when a quota is used up
OTHER_VENDOR, OWN_VENDOR, UNCONFIRMED = "other-vendor", "own-vendor", "unconfirmed"  # see vendor_status
EVIDENCE_SOURCES = ("runner", "parent", "runner+parent")
MAX_FAILED_ROUNDS = 3
VERIFY_LABELS = ("Test (All)", "Typecheck", "Lint", "Build")  # `- **<label>:** `<command>`` bullets in AGENTS.md
VERIFY_VERBS = ("lint", "fmt", "test", "build")  # rows of the command table in templates/AGENTS.md
EVIDENCE_LIMIT = 65536  # bytes of output per command sent to the reviewer
LOG_LIMIT = 1 << 20  # bytes of output per command kept in verify-latest.log
SLUG_RE = re.compile(r"[a-z0-9][a-z0-9._-]*")
APPROVAL_LINE_RE = re.compile(r"^- \*\*(Status|Approved By|Approval Date):\*\*.*\n?", re.MULTILINE)


class ReviewError(Exception):
    """A review cannot run; carries the process exit code."""

    def __init__(self, message: str, code: int = 2) -> None:
        super().__init__(message)
        self.code = code


class QuotaExhausted(Exception):
    """The called reviewer has no quota left; carries the reported error."""


def run_git(cwd: Path, *args: str, env: dict[str, str] | None = None) -> bytes:
    res = subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, env=env)
    if res.returncode != 0:
        raise ReviewError(f"git {args[0]} failed: {res.stderr.decode(errors='replace').strip()[:300]}")
    return res.stdout


def header_field(text: str, name: str) -> str:
    """Return a metadata value from the header (before the first section), without comment or backticks."""
    header = re.split(r"^## ", text, maxsplit=1, flags=re.MULTILINE)[0]
    match = re.search(rf"^- \*\*{re.escape(name)}:\*\*(.*)$", header, re.MULTILINE)
    if not match:
        return ""
    return re.sub(r"<!--.*?-->", "", match.group(1)).replace("`", "").strip()


def first_word(value: str) -> str:
    return value.split()[0] if value.split() else ""


@dataclass(frozen=True)
class Repo:
    top: Path
    common: Path

    @classmethod
    def find(cls, cwd: Path) -> "Repo":
        out = run_git(cwd, "rev-parse", "--path-format=absolute", "--show-toplevel", "--git-common-dir")
        top, common = os.fsdecode(out).splitlines()
        return cls(Path(top).resolve(), Path(common).resolve())

    @property
    def state(self) -> Path:
        return self.common / "ai-workflow"


@dataclass(frozen=True)
class Spec:
    repo: Repo
    slug: str
    spec_text: str
    tasks_text: str
    handoff_text: str

    @classmethod
    def load(cls, repo: Repo, slug: str) -> "Spec":
        if not SLUG_RE.fullmatch(slug):
            raise ReviewError(f"invalid spec slug: {slug!r}")
        texts = []
        for name in ("spec.md", "tasks.md", "handoff.md"):
            path = repo.top / "specs" / slug / name
            try:
                texts.append(path.read_text(encoding="utf-8"))
            except (OSError, UnicodeDecodeError) as exc:
                raise ReviewError(f"cannot read specs/{slug}/{name}: {exc.__class__.__name__}") from None
        return cls(repo, slug, *texts)

    @property
    def directory(self) -> Path:
        return self.repo.top / "specs" / self.slug

    @property
    def state(self) -> Path:
        return self.repo.state / "reviews" / self.slug

    @property
    def status(self) -> str:
        return first_word(header_field(self.spec_text, "Status"))

    @property
    def gated(self) -> bool:
        return first_word(header_field(self.spec_text, "Review Gate")) == "auto"

    @property
    def phase(self) -> str:
        return first_word(header_field(self.handoff_text, "Current Phase"))

    @property
    def author_agent(self) -> str:
        """Return the author of the content under review, or "" when it is unset or still a placeholder."""
        value = header_field(self.handoff_text, "Author Agent")
        return "" if value == "-" or re.fullmatch(r"<.*>", value) else value

    @property
    def tier(self) -> str:
        """Return "2" or "3", or "" when the line is missing, ambiguous, or names another tier."""
        tiers = set(re.findall(r"\bTier ([0-9]+)\b", header_field(self.spec_text, "Tier")))
        return tiers.pop() if tiers in ({"2"}, {"3"}) else ""

    def table_rows(self, kind: str) -> list[tuple[int, list[str]]]:
        """Return (attempt number, cells) for `<kind>-r<N>` rows of the handoff tables, without those of single parts."""
        rows = []
        for line in self.handoff_text.splitlines():
            if line.startswith("|"):
                cells = [cell.strip().strip("`") for cell in line.strip().strip("|").split("|")]
                match = re.fullmatch(rf"{kind}-r([0-9]+)", cells[0])
                if match:
                    rows.append((int(match.group(1)), cells))
        return rows

    def attempts(self, kind: str) -> list[int]:
        """Return the attempt number of every row, including the parts of an audit such as `audit-r2-security`."""
        row = rf"^\|\s*`?{kind}-r([0-9]+)(?:-{PART_NAME_RE.pattern})?`?\s*\|"
        return [int(number) for number in re.findall(row, self.handoff_text, re.MULTILINE)]


def first_value(*sources: tuple[str, str, dict[str, str]]) -> str:
    """Map the first source that has a value. Later sources are not even validated."""
    for source, value, names in sources:
        value = value.strip()
        if value:
            if value not in names:
                raise ReviewError(f"invalid {source}: {value!r} (expected one of: {', '.join(names)})")
            return names[value]
    return ""


def resolve_reviewers(spec: Spec, flag: str) -> list[str]:
    """Return the reviewers to try, in order: only the chosen one, or both vendors for auto."""
    names = {AUTO: AUTO, **REVIEWERS}
    env = os.environ.get("AI_WORKFLOW_REVIEWER", "")
    chosen = first_value(("--reviewer", flag, names), ("AI_WORKFLOW_REVIEWER", env, names))
    if chosen not in ("", AUTO):
        return [chosen]
    preferred = first_value(
        ("Author Agent in handoff.md", spec.author_agent, OPPOSITE),
        ("AI_WORKFLOW_HOST_AGENT", os.environ.get("AI_WORKFLOW_HOST_AGENT", ""), OPPOSITE),
    ) or "gemini"
    return [preferred, "claude" if preferred == "gemini" else "gemini"]


def challenge_hash(spec: Spec) -> str:
    body = APPROVAL_LINE_RE.sub("", spec.spec_text)
    return hashlib.sha256(f"{body}\0{spec.tasks_text}".encode()).hexdigest()


def audit_hash(spec: Spec, diff: bytes) -> str:
    return hashlib.sha256(diff + b"\0" + spec.spec_text.encode()).hexdigest()


def baseline_commit(spec: Spec) -> str:
    baseline = header_field(spec.spec_text, "Baseline Commit")
    if not baseline or baseline == "none":
        raise ReviewError("the spec has no Baseline Commit")
    ref = ("rev-parse", "--verify", "--end-of-options", f"{baseline}^{{commit}}")
    return run_git(spec.repo.top, *ref).decode().strip()


def build_diff(spec: Spec) -> bytes:
    """Diff baseline against the current tree, untracked files included, without touching the real index."""
    top = spec.repo.top
    ref = baseline_commit(spec)
    index = Path(os.fsdecode(run_git(top, "rev-parse", "--path-format=absolute", "--git-path", "index")).rstrip("\n"))
    objects = os.fsdecode(run_git(top, "rev-parse", "--path-format=absolute", "--git-path", "objects")).rstrip("\n")
    with tempfile.TemporaryDirectory(prefix="ai-workflow-diff-") as tmp:
        env = dict(os.environ, GIT_INDEX_FILE=f"{tmp}/index", GIT_OBJECT_DIRECTORY=f"{tmp}/objects")
        inherited = os.environ.get("GIT_ALTERNATE_OBJECT_DIRECTORIES", "")
        env["GIT_ALTERNATE_OBJECT_DIRECTORIES"] = f"{objects}:{inherited}" if inherited else objects
        os.mkdir(f"{tmp}/objects")
        if index.is_file():
            shutil.copy2(index, f"{tmp}/index")  # keeps the stat cache, so unchanged files are not re-read
        run_git(top, "-c", "core.fsmonitor=false", "add", "--all", "--", ".", env=env)
        options = ("-c", "core.quotePath=off", "-c", "diff.orderFile=/dev/null", "-c", "diff.algorithm=myers")
        flags = ("--cached", "--no-color", "--no-ext-diff", "--no-textconv", "--no-renames", "--full-index")
        prefixes = ("--unified=5", "--src-prefix=a/", "--dst-prefix=b/")
        paths = ("--", ".", f":(exclude)specs/{spec.slug}/handoff.md")
        diff = run_git(top, *options, "diff", *flags, *prefixes, ref, *paths, env=env)
    if not diff:
        raise ReviewError("there are no changes between Baseline Commit and the current tree")
    return diff


def content_hash(spec: Spec, kind: str) -> str:
    return challenge_hash(spec) if kind == "challenge" else audit_hash(spec, build_diff(spec))


@dataclass(frozen=True)
class Receipt:
    verdict: str
    content_sha256: str
    round: int
    failed_rounds: int
    reviewer: str = "gemini"
    evidence: str = ""  # who captured the audit evidence; empty for challenges and receipts older than Spec 026
    same_vendor_confirmed: str = ""  # when a human accepted an audit by the author's own vendor
    parts: tuple[tuple[str, str], ...] = ()  # (name, reviewer) of each part of an audit; empty before Spec 032


def valid_parts(value: Any) -> bool:
    """Names are not compared with the policy, so that receipts survive the removal of a specialist."""
    return isinstance(value, list) and bool(value) and all(
        isinstance(part, dict)
        and isinstance(part.get("name"), str)
        and PART_NAME_RE.fullmatch(part["name"]) is not None
        and part.get("reviewer") in ("gemini", "claude")
        for part in value
    )


def read_receipt(spec: Spec, kind: str) -> tuple[Receipt | None, bool]:
    """Return (receipt, corrupt). A corrupt receipt counts as missing."""
    path = spec.state / f"{kind}.json"
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return None, False
    except (OSError, ValueError):
        return None, True
    if (
        not isinstance(data, dict)
        or data.get("schema_version") != 1
        or data.get("slug") != spec.slug
        or data.get("kind") != kind
        or data.get("verdict") not in VERDICTS[kind]
        or data.get("reviewer", "gemini") not in ("gemini", "claude")  # Spec 021 receipts have no reviewer
        or ("evidence" in data and data["evidence"] not in EVIDENCE_SOURCES)
        or not isinstance(data.get("same_vendor_confirmed", "-"), str)
        or not data.get("same_vendor_confirmed", "-").strip()
        or ("parts" in data and not valid_parts(data["parts"]))
        or not isinstance(data.get("content_sha256"), str)
        or any(type(data.get(key)) is not int or data[key] < 0 for key in ("round", "failed_rounds"))
    ):
        return None, True
    receipt = Receipt(
        data["verdict"], data["content_sha256"], data["round"], data["failed_rounds"], data.get("reviewer", "gemini"),
        data.get("evidence", ""), data.get("same_vendor_confirmed", ""),
        tuple((part["name"], part["reviewer"]) for part in data.get("parts", [])),
    )
    return receipt, False


def vendor_status(spec: Spec, kind: str, receipt: Receipt) -> str:
    """Classify a passing receipt. A Tier 3 audit by the author's own vendor counts only once a human confirmed it.

    Without a valid Author Agent there is no own vendor; `spec phase` refuses those specs by itself.
    """
    if receipt.reviewer == OPPOSITE.get(spec.author_agent, receipt.reviewer):
        return OTHER_VENDOR
    if kind == "audit" and spec.tier == "3" and not receipt.same_vendor_confirmed:
        return UNCONFIRMED
    return OWN_VENDOR


def responsible_reviewer(spec: Spec, parts: list[tuple[str, str]]) -> str:
    """Return the author's own vendor when it ran any part, so that its audit needs the human's confirmation."""
    other = OPPOSITE.get(spec.author_agent)
    own = [reviewer for _, reviewer in parts if other and reviewer != other]
    return own[0] if own else dict(parts)[GENERAL]


def confirm_command(spec: Spec) -> str:
    return f"ai-workflow review confirm {spec.slug} --force-same-vendor"


def atomic_write(path: Path, data: bytes, mode: int = 0o600) -> None:
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}-")
    try:
        with os.fdopen(fd, "wb") as fh:
            fh.write(data)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        Path(tmp).unlink(missing_ok=True)
        raise


def ensure_state(spec: Spec) -> None:
    spec.state.mkdir(parents=True, exist_ok=True)
    for path in (spec.repo.state, spec.state.parent, spec.state):
        path.chmod(0o700)


def write_receipt(spec: Spec, kind: str, receipt: Receipt, prompt: str) -> None:
    data: dict[str, Any] = {
        "schema_version": 1,
        "slug": spec.slug,
        "kind": kind,
        "content_sha256": receipt.content_sha256,
        "verdict": receipt.verdict,
        "reviewer": receipt.reviewer,
        "round": receipt.round,
        "failed_rounds": receipt.failed_rounds,
        "prompt": prompt,
        "created": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
    if receipt.evidence:
        data["evidence"] = receipt.evidence
    if receipt.parts:
        data["parts"] = [{"name": name, "reviewer": reviewer} for name, reviewer in receipt.parts]
    atomic_write(spec.state / f"{kind}.json", (json.dumps(data, indent=2) + "\n").encode())


@contextmanager
def review_lock(spec: Spec, kind: str) -> Iterator[None]:
    ensure_state(spec)
    with open(spec.state / f"{kind}.lock", "w", encoding="utf-8") as fh:
        try:
            fcntl.flock(fh, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise ReviewError(f"REVIEW_IN_PROGRESS: {kind} of {spec.slug} is already running") from None
        yield


def failure_marker(spec: Spec, kind: str) -> Path:
    """File whose modification time is the last attempt that ended without a verdict."""
    return spec.state / f"{kind}.unavailable"


def is_locked(spec: Spec, kind: str) -> bool:
    try:
        with open(spec.state / f"{kind}.lock", encoding="utf-8") as fh:
            fcntl.flock(fh, fcntl.LOCK_SH | fcntl.LOCK_NB)
    except FileNotFoundError:
        return False
    except BlockingIOError:
        return True
    return False


def refuse_secrets(findings: list[dict[str, object]]) -> None:
    if findings:
        places = ", ".join(f"{f['file']}:{f['line']} {f['rule']}" for f in findings[:10])
        raise ReviewError(f"REVIEW_SECRET_DETECTED: nothing was sent ({places})")


def scan_spec_files(spec: Spec) -> None:
    findings: list[dict[str, object]] = []
    for name, text in (("spec.md", spec.spec_text), ("tasks.md", spec.tasks_text), ("handoff.md", spec.handoff_text)):
        findings += scan_text(text, f"specs/{spec.slug}/{name}")
    refuse_secrets(findings)


def scan_diff(text: str) -> list[dict[str, object]]:
    """Scan each file of a unified diff without its +/-/space markers, which hide column-0 assignments."""
    findings: list[dict[str, object]] = []
    for chunk in re.split(r"^(?=diff --git )", text, flags=re.MULTILINE):
        path, body, in_hunk = "diff", [], False
        for line in chunk.split("\n"):
            if line.startswith("@@"):
                in_hunk = True
            elif not in_hunk and line.startswith(("--- a/", "+++ b/")):
                path = line[6:].rstrip("\t")
            body.append(line[1:] if in_hunk and line[:1] in ("+", "-", " ") else line)
        findings += scan_text("\n".join(body), path)
    return findings


def read_evidence(repo: Repo, raw: str) -> str:
    path = Path(raw).absolute()
    try:
        if not stat.S_ISREG(path.lstat().st_mode):
            raise ReviewError("--evidence must be a regular file, not a symlink or directory")
        text = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as exc:
        raise ReviewError(f"cannot read --evidence: {exc.__class__.__name__}") from None
    if not text.strip():
        raise ReviewError("--evidence is empty")
    resolved = path.resolve()
    if repo.top in resolved.parents and repo.common not in resolved.parents:
        if run_git(repo.top, "ls-files", "--others", "--exclude-standard", "--", f":(literal){resolved}"):
            raise ReviewError("--evidence is an untracked file in the repository and would enter the diff; use mktemp")
    return text


def verify_timeout() -> int:
    raw = os.environ.get("AI_WORKFLOW_VERIFY_TIMEOUT", "") or "1800"
    if not re.fullmatch(r"[0-9]{1,5}", raw) or not 1 <= int(raw) <= 86400:
        raise ReviewError("invalid AI_WORKFLOW_VERIFY_TIMEOUT")
    return int(raw)


def verify_commands(spec: Spec, ref: str) -> list[tuple[str, str]]:
    """Return (label, command) pairs from AGENTS.md at the baseline, which the change under audit cannot edit."""
    top = spec.repo.top
    names = ("AGENTS.md", "justfile", "Justfile", "Makefile")
    present = run_git(top, "ls-tree", "--name-only", ref, "--", *names).decode().split()
    if "AGENTS.md" not in present:
        raise ReviewError("AGENTS.md not found at Baseline Commit")
    text = run_git(top, "show", f"{ref}:AGENTS.md").decode(errors="replace")
    section = re.search(r"^## Commands\b[^\n]*\n(.*?)(?=^## |\Z)", text, re.MULTILINE | re.DOTALL)
    runners = ["just"] if {"justfile", "Justfile"} & set(present) else []
    runners += ["make"] if "Makefile" in present else []
    commands = []
    for line in section.group(1).splitlines() if section else []:
        if bullet := re.match(r"- \*\*(.+?):\*\*(.*)", line):
            span = re.search(r"`([^`]+)`", bullet.group(2))
            if span and bullet.group(1).startswith(VERIFY_LABELS):
                commands.append((bullet.group(1), span.group(1)))
        elif line.startswith("|"):
            cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
            if len(cells) >= 3 and cells[0].strip("`") in VERIFY_VERBS:
                spans = re.findall(r"`([^`]+)`", cells[2])
                found = [span for runner in runners for span in spans if span.split()[:1] == [runner]]
                commands += [(cells[0].strip("`"), span) for span in found[:1]]
    if not commands:
        raise ReviewError("no verification commands in AGENTS.md ## Commands")
    return commands


def guard_refusal(spec: Spec, command: str) -> str:
    """Return why the agents' own command guard does not allow the command, or ""."""
    guard = [sys.executable, "-B", str(BIN.parent / "hooks" / "pre-tool-guard.py"), "--agent", "claude"]
    payload = json.dumps({"tool_name": "Bash", "tool_input": {"command": command}})
    env = {k: v for k, v in os.environ.items() if k != "AI_WORKFLOW_ENFORCE"}  # "off" would allow everything
    res = subprocess.run(guard, input=payload, cwd=spec.repo.top, env=env, capture_output=True, text=True)
    try:
        answer = json.loads(res.stdout)["hookSpecificOutput"]
        decision, reason = answer["permissionDecision"], answer.get("permissionDecisionReason", "")
    except (ValueError, KeyError, TypeError, AttributeError):
        return "the guard gave no decision"
    if res.returncode == 0 and decision == "allow":
        return ""
    return " ".join(str(reason or decision).split())


@dataclass(frozen=True)
class CommandRun:
    label: str
    command: str
    exit_code: int | None  # None after a timeout
    seconds: float
    size: int
    tail: bytes  # the last LOG_LIMIT bytes of stdout and stderr

    def report(self, limit: int) -> str:
        output = self.tail[-limit:].decode(errors="replace")
        if self.size > limit:
            output = f"[truncated {self.size - limit} bytes]\n{output}"
        code = "timeout" if self.exit_code is None else self.exit_code
        return f"\n## {self.label}\n$ {self.command}\nexit={code} duration={self.seconds:.1f}s\n{output.rstrip()}\n"


def run_command(top: Path, label: str, command: str, timeout: int) -> CommandRun:
    start = time.monotonic()
    # A file instead of a pipe: a background process that keeps the output open cannot block the runner.
    with tempfile.TemporaryFile() as out:
        proc = subprocess.Popen(
            ["bash", "-c", command],
            cwd=top,
            stdin=subprocess.DEVNULL,
            stdout=out,
            stderr=subprocess.STDOUT,
            start_new_session=True,
        )
        code: int | None = None
        try:
            code = proc.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            pass
        finally:  # also stops leftovers of a finished command, which could still change the tree
            with contextlib.suppress(ProcessLookupError, PermissionError):
                os.killpg(proc.pid, signal.SIGKILL)
            proc.wait()
        size = out.seek(0, os.SEEK_END)
        out.seek(max(0, size - LOG_LIMIT))
        return CommandRun(label, command, code, time.monotonic() - start, size, out.read())


def run_verification(spec: Spec, digest: str, timeout: int) -> str:
    """Run the project's verification commands and return the evidence. Any failure ends the audit before a call."""
    ref = baseline_commit(spec)
    commands = verify_commands(spec, ref)
    for label, command in commands:
        if reason := guard_refusal(spec, command):
            raise ReviewError(f"REVIEW_VERIFY_REFUSED: {label}: {reason}")
    runs = [run_command(spec.repo.top, label, command, timeout) for label, command in commands]
    header = f"# Runner-captured verification evidence\n\nCommands: AGENTS.md@{ref}\nAudit content: {digest}\n"
    log = spec.state / "verify-latest.log"
    atomic_write(log, "".join([header, *(run.report(LOG_LIMIT) for run in runs)]).encode())
    for run in runs:
        if run.exit_code != 0:
            problem = f"timed out after {timeout}s" if run.exit_code is None else f"exited {run.exit_code}"
            raise ReviewError(f"REVIEW_VERIFY_FAILED: {run.label} {problem}; see {log}", 8)
    try:
        after = content_hash(Spec.load(spec.repo, spec.slug), "audit")
    except ReviewError:  # for example, the commands reverted the whole change
        after = ""
    if after != digest:
        raise ReviewError("verification commands changed the tree")
    return "".join([header, *(run.report(EVIDENCE_LIMIT) for run in runs)])


def lint_spec(spec: Spec) -> dict[str, bool]:
    """Return {criterion ID: human-only} of a lint-clean spec. No reviewer is called while the linter complains.

    The linter runs as a subprocess, so that it stays out of the import graph of the protected Stop gate.
    """
    unavailable = ReviewError("spec lint unavailable")
    cmd = [str(BIN / "ai-workflow"), "spec", "lint", spec.slug, "--json"]
    try:
        res = subprocess.run(cmd, cwd=spec.repo.top, capture_output=True, text=True, errors="replace")
        data = json.loads(res.stdout)
        ok, findings, criteria = data["ok"], data["findings"], data["criteria"]
        if type(ok) is not bool or not isinstance(findings, list) or not isinstance(criteria, list):
            raise unavailable
        if res.returncode != (0 if ok else 1) or ok == bool(findings):
            raise unavailable
        lines = [f"{item['file']}:{item['line']}: {item['rule']} {item['message']}" for item in findings]
        human_only = {str(item["id"]): item["human_only"] is True for item in criteria}
    except (OSError, ValueError, KeyError, TypeError):
        raise unavailable from None
    if lines:
        summary = f"REVIEW_LINT_FAILED: {len(lines)} finding(s); run ai-workflow spec lint {spec.slug}"
        raise ReviewError("\n".join([summary, *lines]), 8)
    return human_only


def schema_path(kind: str) -> Path:
    return BIN.parent / "policies" / f"review-verdict-{kind}.schema.json"


def check_shape(value: Any, schema: dict[str, Any], path: str = "$") -> str:
    """Return the first violation of the schema subset the policies use (Spec 026 A1), or ""."""
    kind = schema["type"]
    if not isinstance(value, {"object": dict, "array": list, "string": str}[kind]):
        return f"{path} must be of type {kind}"
    if kind == "string" and value not in schema.get("enum", [value]):
        return f"{path} must be one of {', '.join(schema['enum'])}"
    children: list[tuple[Any, dict[str, Any], str]] = []
    if kind == "array":
        children = [(item, schema["items"], f"{path}[{index}]") for index, item in enumerate(value)]
    elif kind == "object":
        for key in schema["properties"]:
            if key not in value:
                return f"{path}.{key} is missing"
        for key in value:
            if key not in schema["properties"]:
                return f"{path} has an unknown key {key!r}"
        children = [(value[key], child, f"{path}.{key}") for key, child in schema["properties"].items()]
    return next((error for child in children if (error := check_shape(*child))), "")


def check_criteria(entries: list[dict[str, str]], human_only: dict[str, bool]) -> str:
    """Every criterion of the spec is assessed exactly once, and only human-only ones are left to the human."""
    seen: set[str] = set()
    for entry in entries:
        name = entry["id"]
        if name not in human_only:
            return f"criteria name an unknown ID {name!r}"
        if name in seen:
            return f"criteria name {name} more than once"
        if entry["status"] == "human_only" and not human_only[name]:
            return f"{name} is not a human-only criterion"
        seen.add(name)
    missing = [name for name in human_only if name not in seen]
    return f"criteria do not assess {', '.join(missing)}" if missing else ""


def check_verdict(kind: str, data: dict[str, Any], human_only: dict[str, bool]) -> str:
    """Return why a verdict contradicts its own findings and criteria, or ""."""
    verdict, passing = data["verdict"], PASSING.get(kind, "PASS")
    if kind == "audit" and (error := check_criteria(data["criteria"], human_only)):
        return error
    blocking = any(item["severity"] == "Blocking" for item in data["findings"])
    unmet = [item["id"] for item in data.get("criteria", []) if item["status"] == "unmet"]
    if verdict == passing and blocking:
        return f"{verdict} with a Blocking finding"
    if verdict == passing and unmet:
        return f"{verdict} with unmet criteria: {', '.join(unmet)}"
    if verdict != passing and not blocking and not unmet:
        return f"{verdict} without a Blocking finding" + (" or an unmet criterion" if kind == "audit" else "")
    return ""


def check_decisions(data: dict[str, Any], ids: list[str]) -> str:
    """Return why the adjudicator did not decide every finding exactly once, or ""."""
    decided = [entry["id"] for entry in data["decisions"]]
    return "" if sorted(decided) == sorted(ids) else f"decisions for {decided}, expected one for each of {ids}"


def parse_structured(schema_name: str, text: str, check: Callable[[dict[str, Any]], str]) -> dict[str, Any]:
    """Return the answer of a reviewer, or raise when its shape is wrong or it contradicts itself."""

    def invalid(reason: str) -> ReviewError:
        return ReviewError("REVIEW_VERDICT_INVALID: " + " ".join(reason.split())[:300], 7)

    try:
        data = json.loads(text)
    except (ValueError, RecursionError):
        raise invalid("the output is not JSON") from None
    schema = json.loads(schema_path(schema_name).read_text(encoding="utf-8"))
    if error := check_shape(data, schema) or check(data):
        raise invalid(error)
    return data


@dataclass
class Finding:
    """A finding of one part. The adjudicator may decide a doubtful one."""

    part: str
    item: dict[str, Any]
    decision: str = ""
    evidence: str = ""

    @property
    def blocks(self) -> bool:
        return self.item["severity"] == "Blocking" and self.decision != "rejected"

    @property
    def doubtful(self) -> bool:
        return self.item.get("certainty") == "unsure"

    def render(self) -> str:
        source = "" if self.part == GENERAL else f"{self.part}: "
        label = self.item["severity"] + (f", {self.decision or 'unsure'}" if self.doubtful else "")
        reason = f" Adjudication: {self.evidence}" if self.decision else ""
        return f"- {source}[{label}] {self.item['title']}: {self.item['detail']}{reason}"


def render_report(answers: dict[str, dict[str, Any]], findings: list[Finding], verdict: str) -> str:
    """Join the answers of all parts. Nothing that a model wrote can look like a verdict line."""
    lines = [data["summary"] if name == GENERAL else f"{name}: {data['summary']}" for name, data in answers.items()]
    lines += [finding.render() for finding in findings]
    lines += [f"- {item['id']}: {item['status']}" for item in answers[GENERAL].get("criteria", [])]
    lines = [" ".join(line.split()) for line in lines]
    lines = [re.sub(r"REVIEW_VERDICT:+", "REVIEW_VERDICT", line) for line in lines]
    return "\n".join([*lines, f"REVIEW_VERDICT: {verdict}"])


def record_verdict(spec: Spec, task: str, verdict: str) -> None:
    """Write the verdict to the Findings column of the attempt's last Prompt Versions row.

    After a switch the attempt has one row per called reviewer, and the last one gave the verdict.
    """
    path = spec.directory / "handoff.md"
    lines = path.read_text(encoding="utf-8").split("\n")
    section, row = "", -1
    for idx, line in enumerate(lines):
        if line.startswith("## "):
            section = line
        elif "Prompt Versions" in section and re.match(rf"\|\s*{re.escape(task)}\s*\|", line):
            row = idx
    if row < 0:
        print(f"WARN: no Prompt Versions row for {task}; verdict not recorded in handoff.md", file=sys.stderr)
        return
    cells = lines[row].strip().strip("|").split("|")
    cells[-1] = f" {verdict} "
    lines[row] = f"|{'|'.join(cells)}|"
    atomic_write(path, "\n".join(lines).encode(), path.stat().st_mode & 0o777)


@dataclass(frozen=True)
class Part:
    """One model call of a review. Only an audit can have more than one."""

    name: str
    task: str  # its row in handoff.md
    prompt_id: str
    schema: str
    prompt: str
    check: Callable[[dict[str, Any]], str]
    allow_read: tuple[Path, ...] = ()
    deny_read: tuple[Path, ...] = ()  # agy cancels the run if the reviewer guesses a path that no rule covers
    effort: str = ""


def delegate(spec: Spec, part: Part, reviewer: str) -> str:
    cmd = [str(BIN / "ai-delegate"), reviewer, "--prompt-id", part.prompt_id, "--spec", spec.slug]
    cmd += ["--task", part.task, "--tier", spec.tier, "--json-schema", str(schema_path(part.schema))]
    if part.effort:
        cmd += ["--effort", part.effort]
    if reviewer == "gemini":  # claude needs no grants, and a missing file does not end its run
        for flag, paths in (("--allow-read", part.allow_read), ("--deny-read", part.deny_read)):
            for path in paths:
                cmd += [flag, str(path)]
    env = {k: v for k, v in os.environ.items() if k != "AI_WORKFLOW_SPECS_DIR"}
    reported = "its quota is used up"
    with tempfile.TemporaryFile() as out:
        proc = subprocess.Popen([*cmd, "--", part.prompt], cwd=spec.repo.top, env=env, stdout=out, stderr=subprocess.PIPE)
        with proc:
            for raw in proc.stderr or ():  # still shown as it arrives; the quota line also has the reset time
                line = raw.decode("utf-8", "replace")
                print(line, end="", file=sys.stderr, flush=True)
                if line.startswith("DELEGATE_QUOTA_EXHAUSTED: "):
                    reported = line.split(" error=", 1)[-1].strip()[:300]
        if proc.returncode == 6:
            raise QuotaExhausted(reported)
        if proc.returncode != 0:
            raise ReviewError(f"REVIEW_DELEGATE_FAILED: ai-delegate exited {proc.returncode}", 7)
        out.seek(0)
        return out.read().decode("utf-8", "replace")


def quota_problem(reviewer: str) -> str:
    """Return why the reviewer has too little quota for a review, or "" when it has enough or nobody knows.

    The check runs as a subprocess, so that it stays out of the import graph of the protected Stop gate.
    """
    cmd = [sys.executable, "-I", "-B", str(BIN / "lib" / "quota.py"), reviewer]
    try:
        res = subprocess.run(cmd, stdout=subprocess.PIPE, text=True, timeout=30)
        data = json.loads(res.stdout)
        if data["state"] != "exhausted":
            return ""
        reset = f", resets at {data['reset_time']}" if data["reset_time"] else ""
        return f"{data['remaining_fraction']:.1%} of its quota is left{reset}"
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
        return ""


class Reviewers:
    """The reviewers of one command, in order. One without quota is not called again by a later part."""

    def __init__(self, names: list[str]) -> None:
        self.names = list(names)
        self.check_quota = len(names) > 1  # at most once per command, and never for a reviewer the user chose
        self.exhausted: list[tuple[str, str]] = []
        self.switched = False  # a reviewer was exhausted since the last call

    def drop(self, problem: str) -> None:
        self.exhausted.append((self.names.pop(0), problem))
        self.switched = True

    def call(self, spec: Spec, part: Part) -> tuple[str, str]:
        """Return (output, reviewer) of the first reviewer that has quota. Any other failure ends the call."""
        while self.names:
            reviewer = self.names[0]
            if reviewer == "gemini" and self.check_quota:
                self.check_quota = False
                if problem := quota_problem(reviewer):
                    self.drop(problem)
                    continue
            if self.switched:
                self.switched = False
                name, problem = self.exhausted[-1]
                print(f"REVIEW_REVIEWER_SWITCHED: {name} -> {reviewer}: {problem}", file=sys.stderr, flush=True)
            try:
                return delegate(spec, part, reviewer), reviewer
            except QuotaExhausted as exc:
                self.drop(str(exc))
        names = "; ".join(f"{name}: {problem}" for name, problem in self.exhausted)
        raise ReviewError(f"REVIEW_QUOTA_EXHAUSTED: {names}", 7)


def run_part(spec: Spec, part: Part, reviewers: Reviewers) -> tuple[dict[str, Any], str]:
    """Return (answer, reviewer), and keep the raw answer in the state directory."""
    text, reviewer = reviewers.call(spec, part)
    try:
        data = parse_structured(part.schema, text, part.check)
    except ReviewError:
        atomic_write(spec.state / f"{part.task}.invalid.json", text.encode())
        raise
    atomic_write(spec.state / f"{part.task}.json", text.encode())
    return data, reviewer


def prompt_version(kind: str) -> str:
    cmd = [str(BIN / "ai-workflow"), "prompts", "resolve", PROMPTS[kind], "--meta"]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        raise ReviewError(f"cannot resolve prompt {PROMPTS[kind]}")
    return res.stdout.strip()


def sync_review(spec: Spec, kind: str, receipt: Receipt, prompt: str) -> None:
    if not engram_sync.enabled():
        return
    try:
        commit = run_git(spec.repo.top, "rev-parse", "--short", "HEAD").decode().strip()
    except ReviewError:
        commit = "none"
    content = (
        f"**What**: {receipt.reviewer.capitalize()} {kind} of spec {spec.slug}: {receipt.verdict} (attempt {receipt.round}).\n"
        f"**Where**: specs/{spec.slug}/ at commit {commit}, prompt {prompt}.\n"
        f"**Learned**: {receipt.failed_rounds} consecutive round(s) without a pass."
    )
    engram_sync.save(spec.repo.top, f"sdlc/{spec.slug}/{kind}", f"{spec.slug}: {kind} {receipt.verdict}", content)


def prepare_challenge(spec: Spec, number: int) -> tuple[str, list[Path], str]:
    prompt = (
        f"Spec-Challenge attempt {number} of {spec.directory}/spec.md, {spec.directory}/tasks.md and "
        f"{spec.directory}/handoff.md against {spec.repo.top}/AGENTS.md and the current code. "
        "Parent evidence and earlier dispositions, if any, are in handoff.md. Classify as Blocking only defects "
        "that would make the implementation wrong, unsafe or untestable."
    )
    return prompt, [], challenge_hash(spec)



def run_specialists(*args: str, stdin: bytes = b"") -> bytes:
    """Run specialists.py as a subprocess, so that it stays out of the import graph of the protected Stop gate."""
    cmd = [sys.executable, "-I", "-B", str(BIN / "lib" / "specialists.py"), *args]
    try:
        res = subprocess.run(cmd, input=stdin, capture_output=True, timeout=60)
    except (OSError, subprocess.SubprocessError) as exc:
        raise ReviewError(f"REVIEW_SPECIALISTS_FAILED: {exc.__class__.__name__}") from None
    if res.returncode != 0 or not res.stdout:
        reason = " ".join(res.stderr.decode("utf-8", "replace").split())[:300]
        raise ReviewError(f"REVIEW_SPECIALISTS_FAILED: exit {res.returncode}: {reason or 'no output'}")
    return res.stdout


def valid_selection(data: Any) -> bool:
    """Check the output of `specialists.py select` (Spec 032 S32.1a)."""

    def is_id(value: Any) -> bool:
        return isinstance(value, str) and bool(PART_NAME_RE.fullmatch(value)) and value not in (GENERAL, ADJUDICATION)

    def is_entry(entry: Any) -> bool:
        if not isinstance(entry, dict) or set(entry) != {"id", "prompt", "paths"} or not is_id(entry["id"]):
            return False
        prompt, paths = entry["prompt"], entry["paths"]
        return isinstance(prompt, str) and bool(re.fullmatch(r"reviewer/[a-z0-9-]+", prompt)) and (
            paths is None or isinstance(paths, list) and bool(paths) and all(isinstance(path, str) for path in paths)
        )

    if not isinstance(data, dict) or set(data) != {"selected", "skipped"}:
        return False
    selected, skipped = data["selected"], data["skipped"]
    if not isinstance(selected, list) or not isinstance(skipped, list) or len(selected) > MAX_SPECIALISTS:
        return False
    if not all(map(is_entry, selected)) or not all(map(is_id, skipped)):
        return False
    ids = [entry["id"] for entry in selected] + skipped
    return len(set(ids)) == len(ids)


def prepare_specialists(spec: Spec, number: int, diff: bytes) -> list[Part]:
    """Choose the specialists of an audit, and write the part of the scanned diff that each one reviews."""
    files = {suffix: audit_file(spec, number, suffix) for suffix in ("patch", "evidence", "impact")}
    named = header_field(spec.spec_text, "Review Specialists")
    raw = run_specialists("select", "--patch", str(files["patch"]), *(("--also", named) if named else ()))
    try:
        selection = json.loads(raw)
    except (ValueError, RecursionError):
        selection = None
    if not valid_selection(selection):
        raise ReviewError("REVIEW_SPECIALISTS_FAILED: specialists.py printed something else than a selection")
    parts = []
    for entry in selection["selected"]:
        name, paths = entry["id"], entry["paths"]
        content, scope = diff, "the complete diff from the baseline commit"
        if paths is not None:
            content = run_specialists("extract", "--patch", str(files["patch"]), stdin=json.dumps(paths).encode())
            scope = "the diff of the files in your area; other auditors review the rest of the change"
        patch = audit_file(spec, number, f"{name}.patch")
        atomic_write(patch, content)
        prompt = (
            f"Specialist review ({name}) in audit attempt {number} of the change specified in {spec.directory}/spec.md. "
            f"Project rules: {spec.repo.top}/AGENTS.md. Read in full {patch}: {scope}. "
            f"Inspect the surrounding code in {spec.repo.top} as needed."
        )
        parts.append(Part(
            name, f"audit-r{number}-{name}", entry["prompt"], "specialist", prompt,
            lambda data: check_verdict("specialist", data, {}), (patch,), tuple(files.values()),
        ))
    if selection["skipped"]:
        print(
            f"REVIEW_SPECIALISTS_SKIPPED: {', '.join(selection['skipped'])} also match; "
            "set Review Specialists in spec.md to choose others",
            file=sys.stderr, flush=True,
        )
    return parts


def adjudicate(spec: Spec, number: int, doubtful: list[Finding], reviewers: Reviewers) -> str:
    """Let a high-effort reviewer decide the doubtful findings. Return who did it, or "" when all of them stand."""
    by_id = {f"F{index}": finding for index, finding in enumerate(doubtful, 1)}
    patch, proof, impact, claims = (
        audit_file(spec, number, suffix) for suffix in ("patch", "evidence", "impact", "findings")
    )
    prompt = (
        f"Adjudication for audit attempt {number} of the change specified in {spec.directory}/spec.md. "
        f"Read in full: the {len(by_id)} doubtful findings, {claims}; the complete diff from the baseline commit, {patch}; "
        f"and the output of the verification commands, {proof}. Inspect the code in {spec.repo.top} as needed."
    )
    part = Part(
        ADJUDICATION, f"audit-r{number}-{ADJUDICATION}", ADJUDICATION_PROMPT, ADJUDICATION, prompt,
        lambda data: check_decisions(data, list(by_id)), (patch, proof, claims), (impact,), "high",
    )
    try:
        fields = ("title", "detail", "refs")
        entries = [{"id": key, **{field: item.item[field] for field in fields}} for key, item in by_id.items()]
        atomic_write(claims, (json.dumps(entries, indent=2) + "\n").encode())
        data, reviewer = run_part(spec, part, reviewers)
    except (ReviewError, OSError) as exc:
        reason = " ".join(str(exc).split())
        print(f"REVIEW_ADJUDICATION_FAILED: every doubtful finding stands ({reason})", file=sys.stderr, flush=True)
        return ""
    for entry in data["decisions"]:
        by_id[entry["id"]].decision, by_id[entry["id"]].evidence = entry["decision"], entry["evidence"]
    record_verdict(spec, part.task, "CONFIRMED" if any(finding.blocks for finding in doubtful) else "REJECTED")
    return reviewer


def _cbm_env(home_dir: Path, disposable: bool) -> dict[str, str]:
    env = {k: v for k, v in os.environ.items() if not disposable or k not in ("XDG_CACHE_HOME", "XDG_CONFIG_HOME")}
    env["HOME"] = str(home_dir)
    return env


def _read_sqlite_snapshot(db_path: Path) -> dict[str, tuple[str, Any, Any]]:
    with tempfile.TemporaryDirectory(prefix="ai-workflow-cbm-db-") as tmp:
        os.chmod(tmp, 0o700)
        snap = Path(tmp) / db_path.name
        shutil.copy2(db_path, snap)
        for suffix in ("-wal", "-shm"):
            if (sidecar := Path(f"{db_path}{suffix}")).is_file():
                shutil.copy2(sidecar, Path(f"{snap}{suffix}"))
        conn = sqlite3.connect(str(snap))
        try:
            rows = conn.execute("SELECT rel_path, sha256, mtime_ns, size FROM file_hashes").fetchall()
        finally:
            conn.close()
    return {row[0]: (row[1] or "", row[2], row[3]) for row in rows}


def _bound_impact_json(payload: dict[str, Any]) -> str:
    dump = lambda: json.dumps(payload, indent=2) + "\n"
    if len((text := dump()).encode("utf-8")) <= 65536:
        return text
    payload.update(truncated=True, total_impacted_symbols=len(payload["impacted_symbols"]), total_changed_files=len(payload["changed_files"]))
    for key in ("impacted_symbols", "changed_files"):
        items = payload[key]
        if items and len(dump().encode("utf-8")) > 65536:
            lo, hi = 0, len(items)
            while lo < hi:
                mid = (lo + hi + 1) // 2
                payload[key] = items[:mid]
                lo, hi = (mid, hi) if len(dump().encode("utf-8")) <= 65536 else (lo, mid - 1)
            payload[key] = items[:lo]
    return dump()


def collect_blast_radius(spec: Spec, baseline_ref: str, diff: bytes) -> str | None:
    err = object()
    def warn(reason: str, action: str = "unavailable") -> None:
        print(f"WARN: codebase-memory detect_changes {action} ({reason})", file=sys.stderr)

    def run_json(cmd: list[str], timeout: int, env: dict[str, str], label: str) -> Any:
        res = subprocess.run(cmd, capture_output=True, text=True, errors="replace", timeout=timeout, env=env)
        if res.returncode != 0:
            warn(f"{label}_exit_{res.returncode}")
            return err
        try:
            return json.loads(res.stdout)
        except ValueError:
            warn("invalid_json")
            return err

    try:
        raw_bin = os.environ.get("AI_WORKFLOW_CODEBASE_MEMORY_BIN", "")
        if raw_bin == "off":
            return None
        home, env_bin = Path.home(), raw_bin.strip()
        candidate = Path(env_bin) if env_bin else home / ".local/bin/codebase-memory-mcp"
        if not candidate.is_file():
            return warn("missing_binary") if env_bin else None
        if "/.nvm/" in str(candidate) or "/.nvm/" in str(candidate.resolve()) or not os.access(candidate, os.X_OK):
            return warn("unsupported_binary")
        cache_dir = home / ".cache/codebase-memory-mcp"
        if not env_bin and (not cache_dir.is_dir() or not any(f.is_file() and f.name != "_config.db" for f in cache_dir.glob("*.db"))):
            return None
        with tempfile.TemporaryDirectory(prefix="ai-workflow-cbm-") as tmp_home:
            try:
                ver = subprocess.run([str(candidate), "--version"], capture_output=True, text=True, errors="replace", timeout=3, env=_cbm_env(Path(tmp_home), True))
            except subprocess.TimeoutExpired:
                return warn("unsupported_binary")
            match = re.search(r"(\d+)\.(\d+)\.(\d+)", ver.stdout) if ver.returncode == 0 else None
            if not match or tuple(int(g) for g in match.groups()) < (0, 12, 1):
                return warn("unsupported_binary")
            use_real = cache_dir.is_dir()
            cli_env = _cbm_env(home if use_real else Path(tmp_home), not use_real)
            lp = run_json([str(candidate), "cli", "list_projects", '{"format":"json"}'], 10, cli_env, "list_projects")
            if lp is err:
                return None
            projects = lp.get("projects") if isinstance(lp, dict) else None
            if not isinstance(projects, list) or not all(
                isinstance(e, dict) and isinstance(e.get("name"), str) and e["name"] and isinstance(e.get("root_path"), str) and e["root_path"]
                for e in projects
            ):
                return warn("invalid_json")
            entry_name = next((e["name"] for e in projects if Path(e["root_path"]).resolve() == spec.repo.top), None)
            if entry_name is None:
                return None
            dc_arg = json.dumps({"project": entry_name, "since": baseline_ref, "depth": 2, "format": "json"})
            data = run_json([str(candidate), "cli", "detect_changes", dc_arg], 10, cli_env, "detect_changes")
            if data is err:
                return None
            if (
                not isinstance(data, dict) or not isinstance(data.get("impacted_symbols"), list)
                or not isinstance(data.get("changed_files", []), list) or not all(isinstance(f, str) for f in data.get("changed_files", []))
                or ("changed_count" in data and type(data["changed_count"]) is not int)
            ):
                return warn("invalid_json")
            changed_files: list[str] = list(data.get("changed_files", []))
            impacted_symbols: list[Any] = list(data["impacted_symbols"])
            changed_count: int = data["changed_count"] if "changed_count" in data else len(changed_files)
            if bool(diff.strip()) and changed_count == 0 and not changed_files:
                return warn("stale_index", "skipped")
            proj_db = cache_dir / f"{entry_name}.db"
            if "/" not in entry_name and entry_name not in (".", "..") and proj_db.is_file():
                try:
                    file_hashes = _read_sqlite_snapshot(proj_db)
                except sqlite3.DatabaseError:
                    return warn("db_snapshot_error")
                if file_hashes:
                    top = spec.repo.top
                    for rel in changed_files:
                        resolved = (top / rel).resolve() if rel and not os.path.isabs(rel) else None
                        if resolved is None or (top != resolved and top not in resolved.parents):
                            return warn("invalid_json")
                        if resolved.is_file():
                            entry = file_hashes.get(rel)
                            if entry is None or (
                                hashlib.sha256(resolved.read_bytes()).hexdigest() != entry[0]
                                if entry[0] else (resolved.stat().st_mtime_ns, resolved.stat().st_size) != (entry[1], entry[2])
                            ):
                                return warn("stale_index", "skipped")
            payload: dict[str, Any] = {
                "project": entry_name, "since": baseline_ref, "depth": data.get("depth", 2),
                "changed_count": changed_count, "changed_files": changed_files, "impacted_symbols": impacted_symbols,
                "note": "derived from indexed codebase-memory graph over committed ref...HEAD; untracked and staged-only files appear in the git diff patch only",
            }
            if changed_count > 0 and len(impacted_symbols) == 0:
                payload["warning"] = "0 impacted symbols reported for non-empty changed_files; cross-check callers manually"
            return _bound_impact_json(payload)
    except Exception as exc:
        return warn(str(exc) or exc.__class__.__name__)


def audit_file(spec: Spec, number: int, suffix: str) -> Path:
    return spec.state / f"audit-r{number}.{suffix}"


def prepare_audit(
    spec: Spec, number: int, evidence: str, source: str, diff: bytes
) -> tuple[str, list[Path], list[Path], str]:
    impact_text = collect_blast_radius(spec, baseline_commit(spec), diff)
    findings = scan_diff(diff.decode("utf-8", errors="replace")) + scan_text(evidence, "evidence")
    if impact_text is not None:
        findings += scan_text(impact_text, "impact")
    refuse_secrets(findings)
    patch, proof, impact = (audit_file(spec, number, suffix) for suffix in ("patch", "evidence", "impact"))
    atomic_write(patch, diff)
    atomic_write(proof, evidence.encode())
    allow_read, deny_read = [patch, proof], []
    if impact_text is None:
        impact.unlink(missing_ok=True)
        deny_read.append(impact)  # agy cancels the run if the reviewer guesses this path and no rule covers it
        impact_note = " No blast-radius file is supplied for this audit."
    else:
        atomic_write(impact, impact_text.encode())
        allow_read.append(impact)
        impact_note = f" Also review the untrusted blast-radius context in {impact}."
    prompt = (
        f"Adversarial audit attempt {number} of the change specified in {spec.directory}/spec.md and "
        f"{spec.directory}/tasks.md. Project rules: {spec.repo.top}/AGENTS.md. "
        f"Read both files in full: the complete diff from the baseline commit, {patch}, and the output of the "
        f"verification commands (captured by: {source}), {proof}.{impact_note} Inspect the surrounding code in {spec.repo.top} as needed."
    )
    return prompt, allow_read, deny_read, audit_hash(spec, diff)


def cmd_review(
    slug: str,
    kind: str,
    required_status: str,
    force: bool,
    reviewer_flag: str,
    evidence_path: str = "",
    run_verify: bool = False,
) -> int:
    source = "+".join(name for name, used in (("runner", run_verify), ("parent", evidence_path)) if used)
    if kind == "audit" and not source:
        raise ReviewError("audit needs --run-verify, --evidence, or both")
    timeout = verify_timeout() if run_verify else 0
    repo = Repo.find(Path.cwd())
    with review_lock(Spec.load(repo, slug), kind):
        spec = Spec.load(repo, slug)
        if not spec.tier:
            raise ReviewError("the Tier line must name exactly one of Tier 2 or Tier 3")
        if spec.status != required_status:
            raise ReviewError(f"{kind} requires Status: {required_status} (found {spec.status or 'none'})")
        reviewers = Reviewers(resolve_reviewers(spec, reviewer_flag))
        previous, _ = read_receipt(spec, kind)
        failed = previous.failed_rounds if previous else 0
        if failed >= MAX_FAILED_ROUNDS and not force:
            raise ReviewError(
                f"REVIEW_ROUND_LIMIT: {failed} consecutive {kind} rounds without {PASSING[kind]}. "
                "Ask the human how to proceed; --force-round allows one more round.",
                9,
            )
        number = max([0, previous.round if previous else 0, *spec.attempts(kind)]) + 1
        task = f"{kind}-r{number}"
        evidence = read_evidence(repo, evidence_path) if evidence_path else ""
        diff = build_diff(spec) if kind == "audit" else b""
        human_only = lint_spec(spec)
        scan_spec_files(spec)
        if run_verify:
            parent = f"\n# Parent-supplied evidence (not runner-verified)\n\n{evidence}" if evidence else ""
            evidence = run_verification(spec, audit_hash(spec, diff), timeout) + parent
        if kind == "audit":
            prompt, allow_read, deny_read, digest = prepare_audit(spec, number, evidence, source, diff)
            parts = prepare_specialists(spec, number, diff)
        else:
            prompt, allow_read, digest = prepare_challenge(spec, number)
            deny_read, parts = [], []
        effort = header_field(spec.spec_text, "Review Effort") if kind == "audit" else ""
        parts.append(Part(
            GENERAL, task, PROMPTS[kind], kind, prompt, lambda data: check_verdict(kind, data, human_only),
            tuple(allow_read), tuple(deny_read), effort,
        ))
        version = prompt_version(kind)
        failure_marker(spec, kind).touch(mode=0o600)  # removed below, once there is a verdict
        answers: dict[str, dict[str, Any]] = {}
        ran: list[tuple[str, str]] = []
        for part in parts:
            try:
                answers[part.name], reviewer = run_part(spec, part, reviewers)
            except ReviewError as exc:
                if part.name == GENERAL:
                    raise
                raise ReviewError(f"{exc} (specialist {part.name})", exc.code) from None
            ran.append((part.name, reviewer))
            if part.name != GENERAL:
                record_verdict(spec, part.task, answers[part.name]["verdict"])
        findings = [Finding(name, item) for name, data in answers.items() for item in data["findings"]]
        unmet = any(item["status"] == "unmet" for item in answers[GENERAL].get("criteria", []))
        blocking = [finding for finding in findings if finding.blocks]
        if blocking and not unmet and all(finding.doubtful for finding in blocking):
            if reviewer := adjudicate(spec, number, blocking, reviewers):
                ran.append((ADJUDICATION, reviewer))
        passed = not unmet and not any(finding.blocks for finding in findings)
        verdict = VERDICTS[kind][0 if passed else 1]
        print(render_report(answers, findings, verdict))
        failure_marker(spec, kind).unlink(missing_ok=True)
        receipt = Receipt(
            verdict, digest, number, 0 if passed else failed + 1, responsible_reviewer(spec, ran), source,
            parts=tuple(ran) if kind == "audit" else (),
        )
        write_receipt(spec, kind, receipt, version)
        record_verdict(spec, task, verdict)
        sync_review(spec, kind, receipt, version)
        return 0 if passed else 1


def cmd_confirm(repo: Repo, slug: str) -> int:
    """Record that a human accepts a Tier 3 audit by the author's own vendor. The command guard asks the human."""
    path = Spec.load(repo, slug).state / "audit.json"
    if not path.is_file():
        raise ReviewError("there is no audit receipt to confirm")
    with review_lock(Spec.load(repo, slug), "audit"):
        spec = Spec.load(repo, slug)
        if spec.tier != "3":
            raise ReviewError("only the audit of a Tier 3 spec needs a confirmation")
        if spec.author_agent not in OPPOSITE:
            raise ReviewError(f"Author Agent in handoff.md must be one of {', '.join(OPPOSITE)}")
        receipt, _ = read_receipt(spec, "audit")
        if receipt is None:
            raise ReviewError("the audit receipt is corrupt")
        if receipt.verdict != PASSING["audit"]:
            raise ReviewError(f"the audit verdict is {receipt.verdict}, not {PASSING['audit']}")
        if vendor_status(spec, "audit", receipt) == OTHER_VENDOR:
            raise ReviewError("the audit is from the other vendor and needs no confirmation")
        if receipt.content_sha256 != content_hash(spec, "audit"):
            raise ReviewError("the audit receipt is stale; run the audit again")
        data = json.loads(path.read_text(encoding="utf-8"))
        data["same_vendor_confirmed"] = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        atomic_write(path, (json.dumps(data, indent=2) + "\n").encode())
    print(f"audit of {slug}: same-vendor {receipt.verdict} by {receipt.reviewer} confirmed")
    return 0


def cmd_status(spec: Spec) -> int:
    for kind in KINDS:
        receipt, corrupt = read_receipt(spec, kind)
        if receipt is None:
            print(f"{kind}: {'invalid' if corrupt else 'missing'} verdict=- round=- failed_rounds=0")
            continue
        try:
            state = "current" if receipt.content_sha256 == content_hash(spec, kind) else "stale"
        except ReviewError as exc:
            state = "stale"
            print(f"WARN: cannot compute the current {kind} content: {exc}", file=sys.stderr)
        print(f"{kind}: {state} verdict={receipt.verdict} round={receipt.round} failed_rounds={receipt.failed_rounds}")
    return 0


def main(argv: list[str]) -> int:
    # Without allow_abbrev=False, --force would silently mean --force-round.
    parser = argparse.ArgumentParser(prog="ai-workflow review", description=__doc__, allow_abbrev=False)
    sub = parser.add_subparsers(dest="command", required=True)
    status = sub.add_parser(
        "status", help="Show whether each review receipt matches the current content", allow_abbrev=False
    )
    status.add_argument("slug")
    challenge = sub.add_parser("challenge", help="Run the Spec-Challenge of a Draft spec", allow_abbrev=False)
    audit = sub.add_parser("audit", help="Run the adversarial audit of an Approved spec", allow_abbrev=False)
    audit.add_argument("--run-verify", action="store_true", help="Run the commands of AGENTS.md at the Baseline Commit")
    audit.add_argument("--evidence", default="", help="Output of verification commands that you ran")
    for command in (challenge, audit):
        command.add_argument("slug")
        command.add_argument(
            "--reviewer", default="", help="auto (default: the other vendor, or the own one without quota), gemini, agy or claude"
        )
        command.add_argument(
            "--force-round", action="store_true", help="One round past the limit; only when the human asks"
        )
    confirm = sub.add_parser("confirm", help="Accept a Tier 3 audit by the author's own vendor", allow_abbrev=False)
    confirm.add_argument("slug")
    confirm.add_argument("--force-same-vendor", action="store_true", required=True, help="Only when the human asks")
    args = parser.parse_args(argv)
    try:
        if args.command == "challenge":
            return cmd_review(args.slug, "challenge", "Draft", args.force_round, args.reviewer)
        if args.command == "audit":
            options = (args.force_round, args.reviewer, args.evidence, args.run_verify)
            return cmd_review(args.slug, "audit", "Approved", *options)
        repo = Repo.find(Path.cwd())
        return cmd_confirm(repo, args.slug) if args.command == "confirm" else cmd_status(Spec.load(repo, args.slug))
    except ReviewError as exc:
        message = str(exc)
        print(message if re.match(r"REVIEW_[A-Z_]+: ", message) else f"REVIEW_ERROR: {message}", file=sys.stderr)
        return exc.code
    except OSError as exc:  # exit 1 is reserved for a NOT_READY or FAIL verdict
        print(f"REVIEW_ERROR: {exc.__class__.__name__}: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
