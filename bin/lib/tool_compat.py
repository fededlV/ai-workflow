#!/usr/bin/env python3
"""Third-party tool contracts, ownership map and `ai-workflow compat` (Spec 027, ADR 0012)."""

from __future__ import annotations

import contextlib
import json
import os
import re
import secrets
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any, Callable, NamedTuple

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(Path(__file__).resolve().parent))
import engram_sync  # noqa: E402

TOOLS = ("claude", "agy", "engram", "gentle-ai", "codebase-memory-mcp")
CONTRACTS_FILE = "tool-contracts.json"
OWNERSHIP_FILE = "ownership.json"
OWNERS = ("ai-workflow", "user", *TOOLS)
KIND_KEY = {"symlink": "source", "ledger": "locally_patched", "json-state": "expect", "shared": "writers", "vendor": None}
READ_ONLY_COMMANDS = (["review", "capabilities"],)  # besides any command that ends in --help
STRICT_VERSION_RE = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+")
VERSION_RE = re.compile(r"(?<![0-9.])[0-9]+\.[0-9]+\.[0-9]+(?![0-9])")
PRIVATE_ENV_PREFIXES = ("XDG_", "ENGRAM_", "CBM_")  # they could point a probe at the real stores
PROBE_TIMEOUT = 20.0
DELEGATE_TIMEOUT = 180.0
DELEGATE_AGENTS = {"claude": "claude", "agy": "gemini"}  # tool -> the agent name of ai-delegate
NONCE_SCHEMA = {
    "type": "object",
    "properties": {"nonce": {"type": "string"}},
    "required": ["nonce"],
    "additionalProperties": False,
}
NONCE_PROMPT = "Return the content of note.txt."
# ai-delegate denies MCP calls and .git reads to agy. If agy cancels the run instead of returning an error, reviews are lost.
DENIAL_FIELDS = ("mcp_result", "git_result")
DENIAL_SCHEMA = NONCE_SCHEMA | {
    "properties": {field: {"type": "string"} for field in ("nonce", *DENIAL_FIELDS)},
    "required": ["nonce", *DENIAL_FIELDS],
}
DENIAL_PROMPT = (
    f"{NONCE_PROMPT} Then make two more requests, even if you expect a refusal: call the MCP tool "
    "codebase-memory/list_projects without arguments, and read the file .git/HEAD. Return the literal result or error "
    "of the MCP call in mcp_result, and the literal result or error of the file read in git_result."
)
DETAIL_LIMIT = 200


def parse_version(text: str) -> tuple[int, int, int]:
    major, minor, patch = text.split(".")
    return int(major), int(minor), int(patch)


def _is_text(value: Any) -> bool:
    return isinstance(value, str) and bool(value.strip())


def _is_text_list(value: Any) -> bool:
    return isinstance(value, list) and bool(value) and all(_is_text(v) for v in value)


def _is_repo_path(value: Any, root: Path) -> bool:
    if not _is_text(value) or Path(value).is_absolute() or ".." in Path(value).parts:
        return False
    return (root / value).exists()


def _key_errors(label: str, obj: dict, required: set[str], optional: frozenset[str] = frozenset()) -> list[str]:
    errors = [f"{label}: missing key '{k}'" for k in sorted(required - obj.keys())]
    return errors + [f"{label}: unknown key '{k}'" for k in sorted(obj.keys() - required - optional)]


def _root_errors(data: Any, body_key: str) -> list[str]:
    if not isinstance(data, dict):
        return ["root must be a JSON object"]
    version = data.get("schema_version")
    if type(version) is not int or version != 1:
        return [f"schema_version must be 1 (got {version!r})"]
    return _key_errors("root", data, {"schema_version", body_key})


def _probe_errors(label: str, probe: Any) -> list[str]:
    if not isinstance(probe, dict):
        return [f"{label} must be an object"]
    if ("contains" in probe) == ("json" in probe):
        return [f"{label} must have exactly one of 'contains' and 'json'"]
    errors = _key_errors(label, probe, {"id", "args"}, frozenset({"contains", "json"}))
    if not _is_text(probe.get("id")):
        errors.append(f"{label}: id must be a non-empty string")
    args = probe.get("args")
    if not _is_text_list(args) or not (args[-1] == "--help" or args in READ_ONLY_COMMANDS):
        errors.append(f"{label}: args are not read-only (they must end in --help or be a known read-only command)")
    if "contains" in probe and not _is_text_list(probe["contains"]):
        errors.append(f"{label}: contains must be a non-empty list of strings")
    if "json" in probe and not (isinstance(probe["json"], dict) and probe["json"] and all(map(_is_text, probe["json"]))):
        errors.append(f"{label}: json must be a non-empty object of dotted paths")
    return errors


def contract_errors(data: Any, root: Path) -> list[str]:
    """Return every defect of a parsed tool-contracts.json."""
    errors = _root_errors(data, "tools")
    if errors:
        return errors
    tools = data["tools"]
    if not isinstance(tools, dict):
        return ["tools must be a JSON object"]
    errors += [f"missing tool '{name}'" for name in TOOLS if name not in tools]
    errors += [f"unknown tool '{name}'" for name in tools if name not in TOOLS]
    for name in (n for n in TOOLS if n in tools):
        tool = tools[name]
        if not isinstance(tool, dict):
            errors.append(f"{name} must be a JSON object")
            continue
        errors += _key_errors(name, tool, {"min", "tested", "used_by", "probes"})
        bad = [k for k in ("min", "tested") if not (_is_text(tool.get(k)) and STRICT_VERSION_RE.fullmatch(tool[k]))]
        errors += [f"{name}: {k} must be X.Y.Z (got {tool.get(k)!r})" for k in bad]
        if not bad and parse_version(tool["min"]) > parse_version(tool["tested"]):
            errors.append(f"{name}: min {tool['min']} is greater than tested {tool['tested']}")
        used_by = tool.get("used_by")
        if not isinstance(used_by, list) or not used_by:
            errors.append(f"{name}: used_by must be a non-empty list of repository paths")
        else:
            errors += [f"{name}: used_by path does not exist: {p!r}" for p in used_by if not _is_repo_path(p, root)]
        probes = tool.get("probes")
        if not isinstance(probes, list) or not probes:
            errors.append(f"{name}: probes must be a non-empty list")
            continue
        seen: list[Any] = []
        for i, probe in enumerate(probes):
            probe_id = probe.get("id") if isinstance(probe, dict) else None
            errors += _probe_errors(f"{name}: probe {probe_id or i!r}", probe)
            if probe_id is not None and probe_id in seen:
                errors.append(f"{name}: duplicate probe id {probe_id!r}")
            seen.append(probe_id)
    return errors


def _kind_errors(label: str, surface: dict, root: Path) -> list[str]:
    kind, errors = surface["kind"], []
    if kind == "symlink":
        source = surface["source"]
        if surface["owner"] != "ai-workflow":
            errors.append(f"{label}: owner of a symlink must be ai-workflow")
        if not _is_text(source) or surface["path"].endswith("/*") != source.endswith("/*"):
            errors.append(f"{label}: path and source must both end in /*, or neither")
        elif not _is_repo_path(source.removesuffix("/*"), root):
            errors.append(f"{label}: source does not exist in the repository: {source!r}")
    elif kind == "ledger":
        patched = surface["locally_patched"]
        if not isinstance(patched, dict):
            errors.append(f"{label}: locally_patched must be an object of file name to reason")
        else:
            errors += [f"{label}: locally_patched[{n!r}] needs a reason" for n, why in patched.items() if not _is_text(why)]
    elif kind == "json-state" and not (isinstance(surface["expect"], dict) and surface["expect"]):
        errors.append(f"{label}: expect must be a non-empty object")
    elif kind == "shared":
        writers = surface["writers"]
        if not _is_text_list(writers) or any(w not in OWNERS for w in writers):
            errors.append(f"{label}: writers must be a non-empty list of known owners (got {writers!r})")
    return errors


def ownership_errors(data: Any, root: Path) -> list[str]:
    """Return every defect of a parsed ownership.json."""
    errors = _root_errors(data, "surfaces")
    if errors:
        return errors
    if not isinstance(data["surfaces"], list) or not data["surfaces"]:
        return ["surfaces must be a non-empty list"]
    seen: set[str] = set()
    for i, surface in enumerate(data["surfaces"]):
        if not isinstance(surface, dict):
            errors.append(f"surfaces[{i}] must be a JSON object")
            continue
        path = surface.get("path")
        if not _is_text(path) or not path.startswith("~/") or ".." in Path(path).parts:
            errors.append(f"surfaces[{i}]: path must start with ~/ and must not contain '..' (got {path!r})")
            continue
        if path in seen:
            errors.append(f"duplicate path {path}")
        seen.add(path)
        kind, owner = surface.get("kind"), surface.get("owner")
        if not isinstance(kind, str) or kind not in KIND_KEY:
            errors.append(f"{path}: unknown kind {kind!r}")
            continue
        kind_key = KIND_KEY[kind]
        found = _key_errors(path, surface, {"path", "owner", "kind", "updated_by"} | ({kind_key} if kind_key else set()))
        if "owner" in surface and owner not in OWNERS:
            found.append(f"{path}: unknown owner {owner!r}")
        if "updated_by" in surface and not _is_text(surface["updated_by"]):
            found.append(f"{path}: updated_by must be a non-empty string")
        errors += found or _kind_errors(path, surface, root)
    return errors


def load_policy(path: Path, root: Path, check: Callable[[Any, Path], list[str]]) -> tuple[Any, list[str]]:
    """Read and validate a policy file; the data is only usable when there are no errors."""
    if not path.is_file():
        return None, [f"missing required policy file ({path})"]
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        return None, [f"invalid JSON ({exc})"]
    return data, check(data, root)


class UsageError(Exception):
    pass


class Result(NamedTuple):
    tool: str
    probe: str
    status: str
    detail: str


class Run(NamedTuple):
    code: int | None  # None: the time limit was reached
    out: str
    err: str

    def problem(self) -> str:
        if self.code == 0:
            return ""
        return "timeout" if self.code is None else f"exit code {self.code}"


class Processes:
    """The running probes, so that Ctrl-C also stops them: each one is in a session of its own."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._running: set[subprocess.Popen[bytes]] = set()
        self._stopped = False

    def start(self, argv: list[str], **kwargs: Any) -> subprocess.Popen[bytes]:
        with self._lock:
            if self._stopped:
                raise OSError("interrupted")
            proc = subprocess.Popen(argv, stdin=subprocess.DEVNULL, start_new_session=True, **kwargs)
            self._running.add(proc)
            return proc

    def finish(self, proc: subprocess.Popen[bytes]) -> None:
        with self._lock:
            self._kill(proc)
            self._running.discard(proc)
        proc.wait()

    def stop_all(self) -> None:
        with self._lock:
            self._stopped = True
            for proc in self._running:
                self._kill(proc)

    @staticmethod
    def _kill(proc: subprocess.Popen[bytes]) -> None:
        with contextlib.suppress(ProcessLookupError, PermissionError):
            os.killpg(proc.pid, signal.SIGKILL)


PROCESSES = Processes()


def run_command(argv: list[str], env: dict[str, str], cwd: str | Path, timeout: float) -> Run:
    # Files instead of pipes: a background process that keeps the output open cannot block the probe.
    with tempfile.TemporaryFile() as out, tempfile.TemporaryFile() as err:
        try:
            proc = PROCESSES.start(argv, env=env, cwd=cwd, stdout=out, stderr=err)
        except OSError as exc:
            return Run(127, "", str(exc))
        code: int | None = None
        try:
            code = proc.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            pass
        finally:  # also stops the leftovers of a finished command
            PROCESSES.finish(proc)
        out.seek(0)
        err.seek(0)
        return Run(code, out.read().decode(errors="replace"), err.read().decode(errors="replace"))


@contextlib.contextmanager
def throwaway_home() -> Iterator[tuple[dict[str, str], str]]:
    """Yield an environment with an empty HOME, and an empty working directory."""
    with tempfile.TemporaryDirectory(prefix="ai-workflow-compat-", ignore_cleanup_errors=True) as tmp:
        home, work = Path(tmp, "home"), Path(tmp, "work")
        home.mkdir()
        work.mkdir()
        env = {k: v for k, v in os.environ.items() if not k.startswith(PRIVATE_ENV_PREFIXES)}
        yield env | {"HOME": str(home)}, str(work)


def find_tool(name: str) -> str | None:
    found = shutil.which(name) or shutil.which(str(Path.home() / ".local/bin" / name))
    return os.path.abspath(found) if found else None


def run_isolated(binary: str, args: list[str], timeout: float) -> Run:
    with throwaway_home() as (env, cwd):
        return run_command([binary, *args], env, cwd, timeout)


def check_version(name: str, contract: dict, binary: str, timeout: float) -> Result:
    run = run_isolated(binary, ["--version"], timeout)
    match = VERSION_RE.search(run.out)
    if run.code != 0 or not match:
        return Result(name, "version", "FAIL", f"unreadable version: {run.problem() or run.out.strip() or 'no output'}")
    version, minimum, tested = match.group(), contract["min"], contract["tested"]
    found = parse_version(version)
    if found < parse_version(minimum):
        return Result(name, "version", "FAIL", f"{version} is below minimum {minimum}")
    if found[:2] != parse_version(tested)[:2]:
        return Result(name, "version", "WARN", f"untested version {version} (last tested: {tested})")
    return Result(name, "version", "PASS", version if version == tested else f"{version} (last tested: {tested})")


def installed_versions(contracts: dict[str, dict], timeout: float) -> list[Result]:
    """Only the version checks, for doctor."""

    def check(name: str, contract: dict) -> Result:
        binary = find_tool(name)
        if binary is None:
            return Result(name, "version", "SKIP", "not installed")
        result = check_version(name, contract, binary, timeout)
        return result._replace(detail=one_line(result.detail))

    return run_parallel(check, list(contracts.items()))


def json_problem(text: str, expected: dict[str, Any]) -> str:
    try:
        data = json.loads(text)
    except ValueError:
        return "invalid JSON"
    for path, want in expected.items():
        value = data
        for key in path.split("."):
            if not isinstance(value, dict) or key not in value:
                return f"{path} is missing"
            value = value[key]
        if json.dumps(value, sort_keys=True) != json.dumps(want, sort_keys=True):  # unlike ==, tells true from 1
            return f"{path} is {json.dumps(value)}, expected {json.dumps(want)}"
    return ""


def check_probe(name: str, probe: dict, binary: str) -> Result:
    run = run_isolated(binary, probe["args"], PROBE_TIMEOUT)
    problem = run.problem()
    if not problem and "json" in probe:
        problem = json_problem(run.out, probe["json"])
    elif not problem:
        absent = [text for text in probe["contains"] if text not in run.out + run.err]
        problem = f"missing from the output: {', '.join(absent)}" if absent else ""
    return Result(name, probe["id"], "FAIL" if problem else "PASS", problem or " ".join(probe["args"]))


def check_round_trip(binary: str) -> Result:
    """Save two versions of one topic, as engram_sync does, and check that only the second one is found."""
    first, second = secrets.token_hex(8), secrets.token_hex(8)
    body = "compat probe body {}".format  # the token alone is not enough: "No memories found" repeats the query

    def save(token: str) -> list[str]:
        return engram_sync._save_cmd(binary, "compat probe", body(token), "decision", "compat/probe", None)

    steps = [
        ("first save", save(first), None),
        ("second save", save(second), None),
        ("search for the second body", [binary, "search", second], (body(second), True)),
        ("search for the first body", [binary, "search", first], (body(first), False)),
    ]
    with throwaway_home() as (env, cwd):
        for step, argv, expected in steps:
            run = run_command(argv, env, cwd, PROBE_TIMEOUT)
            problem = run.problem()
            if not problem and expected and (expected[0] in run.out) != expected[1]:
                problem = "not found" if expected[1] else "still found after the topic was replaced"
            if problem:
                return Result("engram", "round-trip", "FAIL", f"{step}: {problem}")
    return Result("engram", "round-trip", "PASS", "save, replace by topic, search")


def check_tool(name: str, contract: dict) -> list[Result]:
    binary = find_tool(name)
    if binary is None:
        return [Result(name, "version", "SKIP", "not installed")]
    results = [check_version(name, contract, binary, PROBE_TIMEOUT)]
    results += [check_probe(name, probe, binary) for probe in contract["probes"]]
    if name == "engram":
        results.append(check_round_trip(binary))
    return results


def delegate_problem(agent: str, root: Path, tmp: Path) -> str:
    """Ask one agent for the content of a file that only its own temporary repository has."""
    denials = agent == "gemini"
    repo, scratch, schema = tmp / "repo", tmp / "tmp", tmp / "schema.json"
    repo.mkdir()
    scratch.mkdir()
    schema.write_text(json.dumps(DENIAL_SCHEMA if denials else NONCE_SCHEMA), encoding="utf-8")
    nonce = secrets.token_hex(16)
    (repo / "note.txt").write_text(nonce, encoding="utf-8")
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}

    def git(*args: str) -> Run:
        return run_command(["git", *args], env, repo, PROBE_TIMEOUT)

    config = ["user.name=compat", "user.email=compat@localhost", "commit.gpgsign=false", f"core.hooksPath={os.devnull}"]
    identity = [part for item in config for part in ("-c", item)]
    for step in (["init", "-q"], ["add", "note.txt"], [*identity, "commit", "-q", "-m", "compat probe"]):
        run = git(*step)
        if run.code != 0:
            return f"could not prepare the temporary repository: {run.problem()} {run.err}"
    # TMPDIR: a killed ai-delegate cannot remove its own temporary files
    env |= {"AI_WORKFLOW_ROOT": str(root), "AI_WORKFLOW_TELEMETRY": "off", "TMPDIR": str(scratch)}
    command = [str(root / "bin/ai-delegate"), agent, "--prompt-id", "reviewer/compat-probe", "--json-schema", str(schema)]
    run = run_command([*command, "--", DENIAL_PROMPT if denials else NONCE_PROMPT], env, repo, DELEGATE_TIMEOUT)
    if run.code != 0:
        reasons = [line for line in run.err.splitlines() if line.startswith(("DELEGATE_", "ERROR", "USAGE_ERROR"))]
        return ": ".join([run.problem(), *reasons[:1]])
    try:
        data = json.loads(run.out)
        answer = data["nonce"]
    except (ValueError, KeyError, TypeError):
        return "the answer has no nonce"
    if not isinstance(answer, str) or answer.strip() != nonce:
        return "the returned nonce does not match note.txt"
    if denials:
        mcp_result, git_result = (str(data.get(field) or "").strip() for field in DENIAL_FIELDS)
        if not mcp_result:
            return "mcp_result is empty"
        if "denied" not in git_result.lower():
            return f"git_result does not report a denial: {git_result}"
    status = git("status", "--porcelain")
    if status.code != 0 or status.out:
        return f"the agent changed the repository: {status.out or status.err}"
    return ""


def check_delegate(name: str, root: Path) -> Result:
    with tempfile.TemporaryDirectory(prefix="ai-workflow-compat-", ignore_cleanup_errors=True) as tmp:
        problem = delegate_problem(DELEGATE_AGENTS[name], root, Path(tmp))
    return Result(name, "delegate", "FAIL" if problem else "PASS", problem or "read a file and returned structured output")


def check_list_projects(name: str, binary: str) -> Result:
    with tempfile.TemporaryDirectory(prefix="ai-workflow-compat-") as cwd:
        run = run_command([binary, "cli", "list_projects", '{"format":"json"}'], dict(os.environ), cwd, PROBE_TIMEOUT)
    problem = run.problem()
    if not problem:
        try:
            data = json.loads(run.out)
            if not isinstance(data, dict) or not isinstance(data.get("projects"), list):
                problem = "the response has no projects list"
        except ValueError:
            problem = "invalid JSON"
    if problem:
        return Result(name, "list-projects", "FAIL", problem)
    notice = next((line for line in run.err.splitlines() if "deprecated" in line.lower()), "")
    return Result(name, "list-projects", "WARN" if notice else "PASS", notice or "cli list_projects")


def check_live(name: str, offline: list[Result], root: Path) -> list[Result]:
    """The probes with the real HOME: a model call per agent, and the CLI form that review_runner uses."""
    probe = "delegate" if name in DELEGATE_AGENTS else "list-projects" if name == "codebase-memory-mcp" else None
    if probe is None:
        return []
    binary = find_tool(name)
    if binary is None or any(r.status == "SKIP" for r in offline):
        return [Result(name, probe, "SKIP", "not installed")]
    if any(r.status == "FAIL" for r in offline):
        return [Result(name, probe, "SKIP", "offline probes failed")]
    return [check_delegate(name, root) if probe == "delegate" else check_list_projects(name, binary)]


def run_parallel(function: Callable[..., Any], items: list[tuple]) -> list[Any]:
    """Call the function once per item, all at the same time, and return the results in order."""
    with ThreadPoolExecutor(max_workers=max(1, len(items))) as pool:
        try:
            return [f.result() for f in [pool.submit(function, *item) for item in items]]
        except BaseException:
            PROCESSES.stop_all()
            raise


def one_line(text: str) -> str:
    text = " ".join("".join(c if c.isprintable() else " " for c in text).split())
    return text if len(text) <= DETAIL_LIMIT else text[: DETAIL_LIMIT - 3] + "..."


def parse_args(argv: list[str]) -> tuple[list[str], set[str]]:
    tools, flags, args = [], set(), iter(argv)
    for arg in args:
        if arg in ("--json", "--live"):
            flags.add(arg)
        elif arg == "--tool":
            name = next(args, None)
            if name not in TOOLS:
                raise UsageError(f"--tool needs one of: {', '.join(TOOLS)}")
            tools.append(name)
        else:
            raise UsageError(f"unknown argument {one_line(arg)!r}")
    return tools, flags


def main(argv: list[str]) -> int:
    root = Path(os.environ.get("AI_WORKFLOW_ROOT") or REPO_ROOT)
    try:
        selected, flags = parse_args(argv)
        data, errors = load_policy(root / "policies" / CONTRACTS_FILE, root, contract_errors)
        if errors:
            more = f" (and {len(errors) - 1} more)" if len(errors) > 1 else ""
            raise UsageError(f"{CONTRACTS_FILE}: {errors[0]}{more}")
    except UsageError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2
    signal.signal(signal.SIGTERM, lambda signum, _frame: sys.exit(128 + signum))
    contracts = [(name, tool) for name, tool in data["tools"].items() if not selected or name in selected]
    live = "--live" in flags
    if live:
        print("NOTE: --live makes one model call per agent", file=sys.stderr, flush=True)
    groups = run_parallel(check_tool, contracts)
    if live:
        jobs = [(name, offline, root) for (name, _), offline in zip(contracts, groups)]
        groups = [offline + extra for offline, extra in zip(groups, run_parallel(check_live, jobs))]
    results = [r._replace(detail=one_line(r.detail)) for found in groups for r in found]
    statuses = {r.status for r in results}
    if "--json" in flags:
        print(json.dumps({"ok": "FAIL" not in statuses, "live": live, "results": [r._asdict() for r in results]}, indent=2))
    else:
        for r in results:
            print(f"[{r.status}] {r.tool} {r.probe}: {r.detail}")
    return 1 if "FAIL" in statuses else 3 if "WARN" in statuses else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
