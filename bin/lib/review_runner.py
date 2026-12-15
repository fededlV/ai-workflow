#!/usr/bin/env python3
"""Cross-vendor review runner with content-bound receipts (Spec 021)."""

from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from contextlib import contextmanager
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterator

KINDS = ("challenge", "audit")
PASSING = {"challenge": "READY", "audit": "PASS"}
VERDICTS = {"challenge": ("READY", "NOT_READY"), "audit": ("PASS", "FAIL")}
MAX_FAILED_ROUNDS = 3
SLUG_RE = re.compile(r"[a-z0-9][a-z0-9._-]*")
APPROVAL_LINE_RE = re.compile(r"^- \*\*(Status|Approved By|Approval Date):\*\*.*\n?", re.MULTILINE)


class ReviewError(Exception):
    """A review cannot run; carries the process exit code."""

    def __init__(self, message: str, code: int = 2) -> None:
        super().__init__(message)
        self.code = code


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
    def tier(self) -> str:
        """Return "2" or "3", or "" when the line is missing, ambiguous, or names another tier."""
        tiers = set(re.findall(r"\bTier ([0-9]+)\b", header_field(self.spec_text, "Tier")))
        return tiers.pop() if tiers in ({"2"}, {"3"}) else ""

    def table_rows(self, kind: str) -> list[tuple[int, list[str]]]:
        """Return (attempt number, cells) for `<kind>-r<N>` rows of the handoff tables."""
        rows = []
        for line in self.handoff_text.splitlines():
            if line.startswith("|"):
                cells = [cell.strip().strip("`") for cell in line.strip().strip("|").split("|")]
                match = re.fullmatch(rf"{kind}-r([0-9]+)", cells[0])
                if match:
                    rows.append((int(match.group(1)), cells))
        return rows


def challenge_hash(spec: Spec) -> str:
    body = APPROVAL_LINE_RE.sub("", spec.spec_text)
    return hashlib.sha256(f"{body}\0{spec.tasks_text}".encode()).hexdigest()


def content_hash(spec: Spec, kind: str) -> str:
    return challenge_hash(spec)


@dataclass(frozen=True)
class Receipt:
    verdict: str
    content_sha256: str
    round: int
    failed_rounds: int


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
        or not isinstance(data.get("content_sha256"), str)
        or any(type(data.get(key)) is not int or data[key] < 0 for key in ("round", "failed_rounds"))
    ):
        return None, True
    return Receipt(data["verdict"], data["content_sha256"], data["round"], data["failed_rounds"]), False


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
        "round": receipt.round,
        "failed_rounds": receipt.failed_rounds,
        "prompt": prompt,
        "created": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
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


def is_locked(spec: Spec, kind: str) -> bool:
    try:
        with open(spec.state / f"{kind}.lock", encoding="utf-8") as fh:
            fcntl.flock(fh, fcntl.LOCK_SH | fcntl.LOCK_NB)
    except FileNotFoundError:
        return False
    except BlockingIOError:
        return True
    return False


def cmd_status(spec: Spec) -> int:
    for kind in KINDS:
        receipt, corrupt = read_receipt(spec, kind)
        if receipt is None:
            print(f"{kind}: {'invalid' if corrupt else 'missing'} verdict=- round=- failed_rounds=0")
            continue
        try:
            state = "current" if receipt.content_sha256 == content_hash(spec, kind) else "stale"
        except ReviewError:
            state = "stale"
        print(f"{kind}: {state} verdict={receipt.verdict} round={receipt.round} failed_rounds={receipt.failed_rounds}")
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="ai-workflow review", description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    status = sub.add_parser("status", help="Show whether each review receipt matches the current content")
    status.add_argument("slug")
    args = parser.parse_args(argv)
    try:
        spec = Spec.load(Repo.find(Path.cwd()), args.slug)
        return cmd_status(spec)
    except ReviewError as exc:
        message = str(exc)
        print(message if re.match(r"REVIEW_[A-Z_]+: ", message) else f"REVIEW_ERROR: {message}", file=sys.stderr)
        return exc.code


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
