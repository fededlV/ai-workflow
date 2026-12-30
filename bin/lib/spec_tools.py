#!/usr/bin/env python3
"""Deterministic checks for specs/<slug>/ (Spec 026). Never calls a model or the network."""

from __future__ import annotations

import argparse
import contextlib
import io
import json
import re
import sys
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import NoReturn

sys.path.insert(0, str(Path(__file__).resolve().parent))
import review_gate  # noqa: E402
import review_runner as rr  # noqa: E402
import specialists  # noqa: E402

ID = r"S[0-9][0-9A-Za-z.]*"
GROUP_RE = re.compile(rf"^### `({ID})`:")
LEAF_RE = re.compile(rf"^- \*\*`({ID})`(?: \([^)\n]*\))?:\*\*")
TASK_RE = re.compile(r"^### `(T[0-9][0-9A-Za-z.]*)`:")
SECTION_RE = re.compile(r"^## ([1-6])\.")
COVERED_RE = re.compile(rf"`({ID})`(?:\s*[\u2013-]\s*`({ID})`)?")
MARKERS = tuple(re.compile(rf"^\s*- \*\*{name}:\*\*") for name in ("Given", "When", "Then"))
REQUIRED_FIELDS = (
    "Change ID",
    "Tier",
    "Surfaces",
    "Status",
    "Approved By",
    "Approval Date",
    "Review Gate",
    "Baseline Commit",
    "Created",
)
TASK_FIELDS = {
    "Covers Spec IDs": "- **Covers Spec IDs:**",
    "Status": "- **Status:**",
    "Verification Command": "- **Verification Command",
}
PHASES = ("Align/Specify", "Challenge", "Build", "Verify", "Complete")


@dataclass(frozen=True, order=True)
class Finding:
    file: str
    line: int
    rule: str
    message: str


@dataclass(frozen=True)
class Leaf:
    id: str
    line: int
    group: str
    human_only: bool


@dataclass
class Criteria:
    groups: dict[str, int] = field(default_factory=dict)  # ID -> line of the first occurrence
    leaves: list[Leaf] = field(default_factory=list)

    def resolve(self, first: str, last: str) -> set[str] | None:
        """Return the leaves covered by an ID or a range, or None when it is unknown or malformed."""
        ids = {leaf.id for leaf in self.leaves}
        if not last:
            members = {leaf.id for leaf in self.leaves if leaf.group == first}
            return members | ({first} & ids) if first in ids or first in self.groups else None
        ends = [re.fullmatch(r"(.*[^a-z])([a-z])", value) for value in (first, last)]
        if not ends[0] or not ends[1] or ends[0].group(1) != ends[1].group(1):
            return None
        letters = range(ord(ends[0].group(2)), ord(ends[1].group(2)) + 1)
        wanted = {ends[0].group(1) + chr(letter) for letter in letters}
        return wanted if wanted and wanted <= ids else None


def block(lines: list[str], start: int, *stops: re.Pattern[str]) -> list[str]:
    """Return the lines after index start, up to the next `##`/`###` heading or a line matching a stop pattern."""
    end = start + 1
    while end < len(lines) and not re.match(r"###? ", lines[end]) and not any(s.match(lines[end]) for s in stops):
        end += 1
    return lines[start + 1 : end]


class Linter:
    def __init__(self, spec: rr.Spec) -> None:
        self.spec = spec
        self.findings: list[Finding] = []
        self.criteria = Criteria()

    def add(self, name: str, line: int, rule: str, message: str) -> None:
        self.findings.append(Finding(f"specs/{self.spec.slug}/{name}", line, rule, message))

    def run(self) -> list[Finding]:
        self.check_header()
        self.check_review_choices()
        self.check_sections()
        self.check_tasks()
        self.check_handoff()
        return sorted(self.findings)

    @staticmethod
    def find_field(text: str, name: str) -> int:
        """Return the line of a header field, or 0 when it is absent."""
        for number, line in enumerate(text.split("\n"), 1):
            if line.startswith("## "):
                break
            if line.startswith(f"- **{name}:**"):
                return number
        return 0

    @classmethod
    def field_line(cls, text: str, name: str) -> int:
        """Return the line to report for a header field: its own, or 1 when it is absent."""
        return cls.find_field(text, name) or 1

    def check_header(self) -> None:
        text = self.spec.spec_text
        values = {name: rr.header_field(text, name) for name in REQUIRED_FIELDS}

        def report(name: str, rule: str, message: str) -> None:
            self.add("spec.md", self.field_line(text, name), rule, message)

        for name, value in values.items():
            if not value:
                report(name, "SL01", f"{name} is missing or empty")
        if values["Change ID"] and values["Change ID"] != self.spec.slug:
            report("Change ID", "SL02", f"Change ID {values['Change ID']!r} does not match the directory")
        if values["Tier"] and not self.spec.tier:
            report("Tier", "SL03", "Tier must name exactly one of Tier 2 or Tier 3")
        status, baseline = self.spec.status, values["Baseline Commit"]
        if values["Status"] and status not in ("Draft", "Approved"):
            report("Status", "SL04", f"Status must be Draft or Approved, not {status!r}")
        if status == "Approved":
            if values["Approved By"] == "<pending>":
                report("Approved By", "SL05", "an Approved spec needs Approved By")
            if values["Approval Date"] and not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", values["Approval Date"]):
                report("Approval Date", "SL05", "an Approved spec needs an Approval Date as YYYY-MM-DD")
        if baseline and status in ("Draft", "Approved") and not self.resolves(baseline):
            if status == "Approved" or not re.fullmatch(r"<.*>", baseline):
                report("Baseline Commit", "SL05", f"Baseline Commit {baseline!r} is not a commit")

    def check_review_choices(self) -> None:
        """Check the optional lines. A line without a value is present, so it is an error."""
        text = self.spec.spec_text
        if line := self.find_field(text, "Review Specialists"):
            try:
                known = specialists.load_policy()
            except specialists.SpecialistsError as exc:
                raise rr.ReviewError(str(exc)) from None
            try:
                specialists.parse_ids(rr.header_field(text, "Review Specialists"), known)
            except specialists.SpecialistsError as exc:
                self.add("spec.md", line, "SL15", f"Review Specialists: {exc}")
        if line := self.find_field(text, "Review Effort"):
            if (effort := rr.header_field(text, "Review Effort")) != "high":
                self.add("spec.md", line, "SL15", f"Review Effort must be high, not {effort!r}")

    def resolves(self, ref: str) -> bool:
        try:
            rr.run_git(self.spec.repo.top, "rev-parse", "--verify", "--end-of-options", f"{ref}^{{commit}}")
        except rr.ReviewError:
            return False
        return True

    def check_sections(self) -> None:
        lines = self.spec.spec_text.split("\n")
        headings = [(int(m.group(1)), i) for i, line in enumerate(lines) if (m := SECTION_RE.match(line))]
        present = {number for number, _ in headings}
        for number in range(1, 7):
            if number not in present:
                self.add("spec.md", 1, "SL06", f"section '## {number}.' is missing")
        highest = 0
        for number, index in headings:
            if number <= highest:
                self.add("spec.md", index + 1, "SL06", f"section '## {number}.' is repeated or out of order")
            highest = max(highest, number)
        start = next((index for number, index in headings if number == 3), None)
        if start is None:
            return
        end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith("## ")), len(lines))
        self.check_criteria(lines[:end], start)
        if not self.criteria.leaves:
            self.add("spec.md", start + 1, "SL06", "section 3 has no acceptance criteria")

    def check_criteria(self, lines: list[str], start: int) -> None:
        seen: set[str] = set()
        group = ""
        for index in range(start + 1, len(lines)):
            line = lines[index]
            heading, leaf = GROUP_RE.match(line), LEAF_RE.match(line)
            if line.startswith("### "):
                group = heading.group(1) if heading else ""
            match = heading or leaf
            if not match:
                continue
            name = match.group(1)
            if name in seen:
                self.add("spec.md", index + 1, "SL08", f"{name} is used more than once")
            seen.add(name)
            if heading:
                self.criteria.groups.setdefault(name, index + 1)
                continue
            body = block(lines, index, LEAF_RE)
            human_only = any("Route: human-only" in text for text in [line, *body])
            self.criteria.leaves.append(Leaf(name, index + 1, group, human_only))
            remaining = iter(body)
            if not all(any(marker.match(text) for text in remaining) for marker in MARKERS):
                self.add("spec.md", index + 1, "SL07", f"{name} needs Given, When and Then, in that order")
        for name, number in self.criteria.groups.items():
            if not any(leaf.group == name for leaf in self.criteria.leaves):
                self.add("spec.md", number, "SL09", f"group {name} has no criteria")

    def check_tasks(self) -> None:
        lines = self.spec.tasks_text.split("\n")
        covered: set[str] = set()
        for index, line in enumerate(lines):
            if not (match := TASK_RE.match(line)):
                continue
            body = block(lines, index)
            for name, prefix in TASK_FIELDS.items():
                if not any(text.startswith(prefix) for text in body):
                    self.add("tasks.md", index + 1, "SL10", f"{match.group(1)} has no {name} line")
            for offset, text in enumerate(body):
                if not text.startswith(TASK_FIELDS["Covers Spec IDs"]):
                    continue
                for first, last in COVERED_RE.findall(text):
                    members = self.criteria.resolve(first, last)
                    if members is None:
                        what = f"range {first}-{last} is malformed" if last else f"{first} is not in spec.md"
                        self.add("tasks.md", index + offset + 2, "SL11", f"{match.group(1)}: {what}")
                    covered |= members or set()
        for leaf in self.criteria.leaves:
            if leaf.id not in covered:
                self.add("spec.md", leaf.line, "SL12", f"no task covers {leaf.id}")

    def check_handoff(self) -> None:
        text = self.spec.handoff_text
        phase = rr.header_field(text, "Current Phase")
        if phase not in PHASES:
            message = f"Current Phase must be one of {', '.join(PHASES)}"
            self.add("handoff.md", self.field_line(text, "Current Phase"), "SL13", message)
        if phase != "Align/Specify" and self.spec.author_agent not in rr.OPPOSITE:
            message = f"Author Agent must be one of {', '.join(rr.OPPOSITE)}"
            self.add("handoff.md", self.field_line(text, "Author Agent"), "SL14", message)


def cmd_lint(spec: rr.Spec, as_json: bool) -> int:
    linter = Linter(spec)
    findings = linter.run()
    if as_json:
        criteria = [{"id": c.id, "line": c.line, "human_only": c.human_only} for c in linter.criteria.leaves]
        data = {"slug": spec.slug, "ok": not findings, "findings": [asdict(f) for f in findings], "criteria": criteria}
        print(json.dumps(data))
    elif not findings:
        print(f"LINT_OK {spec.slug}")
    else:
        for item in findings:
            print(f"{item.file}:{item.line}: {item.rule} {item.message}")
    return 1 if findings else 0


class PhaseRefused(Exception):
    """A phase transition whose precondition is not met."""


def require_lint(spec: rr.Spec) -> None:
    if findings := Linter(spec).run():
        raise PhaseRefused(f"{len(findings)} lint finding(s); run ai-workflow spec lint {spec.slug}")


def require_status(spec: rr.Spec, status: str) -> None:
    if spec.status != status:
        raise PhaseRefused(f"the spec needs Status: {status} (found {spec.status or 'none'})")


def require_author(spec: rr.Spec) -> None:
    if spec.author_agent not in rr.OPPOSITE:
        raise PhaseRefused(f"Author Agent in handoff.md must be one of {', '.join(rr.OPPOSITE)}")


def require_receipt(spec: rr.Spec, kind: str) -> str:
    """Refuse unless the receipt passed and matches the current content. Return a note for a same-vendor review.

    A same-vendor audit of a Tier 3 spec also needs the human's confirmation.
    """
    require_author(spec)
    receipt, corrupt = rr.read_receipt(spec, kind)
    if receipt is None:
        raise PhaseRefused(f"the {kind} receipt is corrupt" if corrupt else f"there is no {kind} receipt")
    if receipt.verdict != rr.PASSING[kind]:
        raise PhaseRefused(f"the {kind} verdict is {receipt.verdict}, not {rr.PASSING[kind]}")
    try:
        current = rr.content_hash(spec, kind)
    except (rr.ReviewError, OSError) as exc:
        raise PhaseRefused(f"cannot compute the current {kind} content: {exc}") from None
    if receipt.content_sha256 != current:
        raise PhaseRefused(f"the {kind} receipt is stale; run the {kind} again")
    status = rr.vendor_status(spec, kind, receipt)
    if status == rr.UNCONFIRMED:
        raise PhaseRefused(f"the {kind} is from the author's own vendor; the human must run {rr.confirm_command(spec)}")
    return "" if status == rr.OTHER_VENDOR else f"NOTE: same-vendor {kind}"


def require_tasks_done(spec: rr.Spec) -> None:
    with contextlib.redirect_stderr(io.StringIO()):  # a refusal prints exactly one line
        tasks = review_gate.parse_tasks(spec)
    if tasks.unparsed:
        raise PhaseRefused(f"{tasks.unparsed} task(s) in tasks.md cannot be read; each needs an ID and a Status line")
    if not tasks.total:
        raise PhaseRefused("tasks.md has no tasks")
    if unfinished := tasks.pending + tasks.blocked:
        raise PhaseRefused(f"unfinished tasks: {', '.join(unfinished)}")


def check_transition(spec: rr.Spec, current: str, target: str) -> str:
    """Refuse a transition whose preconditions are not met. Return a note to print once it is done, or ""."""
    match (current, target):
        case ("Align/Specify", "Challenge"):
            require_author(spec)
            require_lint(spec)
            require_status(spec, "Draft")
        case ("Align/Specify" | "Challenge", "Build"):
            require_lint(spec)
            require_status(spec, "Approved")
            if spec.tier == "3":
                return require_receipt(spec, "challenge")
        case ("Build", "Verify"):
            require_status(spec, "Approved")
            require_tasks_done(spec)
        case ("Verify", "Complete"):
            require_status(spec, "Approved")
            return require_receipt(spec, "audit")
        case ("Challenge", "Align/Specify") | ("Verify", "Build"):
            pass
        case _:
            raise PhaseRefused(f"{current} -> {target} is not allowed")
    return ""


def cmd_phase(spec: rr.Spec, target: str) -> int:
    current = rr.header_field(spec.handoff_text, "Current Phase")
    for phase in (current, target):
        if phase not in PHASES:
            raise rr.ReviewError(f"unknown phase {phase!r} (expected one of: {', '.join(PHASES)})")
    if current == target:
        print(f"PHASE {spec.slug}: {target} (unchanged)")
        return 0
    try:
        note = check_transition(spec, current, target)
    except PhaseRefused as exc:
        print("PHASE_REFUSED: " + " ".join(str(exc).split()), file=sys.stderr)
        return 1
    path = spec.directory / "handoff.md"
    # Bytes keep line endings; the first match is the header line that was read above.
    line = rb"(?m)^- \*\*Current Phase:\*\*[^\r\n]*"
    data = re.sub(line, f"- **Current Phase:** `{target}`".encode(), path.read_bytes(), count=1)
    rr.atomic_write(path, data, path.stat().st_mode & 0o777)
    print(f"PHASE {spec.slug}: {current} -> {target}")
    if note:
        print(note, file=sys.stderr)
    return 0


class Parser(argparse.ArgumentParser):
    def error(self, message: str) -> NoReturn:
        raise rr.ReviewError(message)


def main(argv: list[str]) -> int:
    parser = Parser(prog="ai-workflow spec", description=__doc__, allow_abbrev=False)
    sub = parser.add_subparsers(dest="command", required=True)
    lint = sub.add_parser("lint", help="Check the structure of a spec", allow_abbrev=False)
    lint.add_argument("slug")
    lint.add_argument("--json", action="store_true", help="Print one JSON object")
    phase = sub.add_parser("phase", help="Move Current Phase when its preconditions are met", allow_abbrev=False)
    phase.add_argument("slug")
    phase.add_argument("phase", help=", ".join(PHASES))
    try:
        args = parser.parse_args(argv)
        spec = rr.Spec.load(rr.Repo.find(Path.cwd()), args.slug)
        return cmd_lint(spec, args.json) if args.command == "lint" else cmd_phase(spec, args.phase)
    except (rr.ReviewError, OSError) as exc:
        print("ERROR: " + " ".join(str(exc).split()), file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
