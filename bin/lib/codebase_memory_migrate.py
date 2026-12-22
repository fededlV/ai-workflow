#!/usr/bin/env python3
"""Shared codebase-memory constants, WAL-safe SQLite snapshot reader, and retired codegraph discovery."""

from __future__ import annotations

import argparse
import copy
import datetime
import hashlib
import json
import os
import pwd
import re
import shutil
import signal
import sqlite3
import subprocess
import sys
import tempfile
from collections.abc import Mapping, Sequence
from pathlib import Path
from typing import NamedTuple

CBM_READONLY_TOOLS = (
    "search_graph",
    "get_code_snippet",
    "trace_path",
    "detect_changes",
    "get_architecture",
    "query_graph",
    "search_code",
    "get_graph_schema",
    "list_projects",
    "index_status",
)
CBM_MUTATING_TOOLS = (
    "index_repository",
    "delete_project",
    "manage_adr",
    "ingest_traces",
)
MIN_CBM_VERSION = (0, 12, 1)

CODEGRAPH_MD_RE = re.compile(
    r"<!--\s*/?gentle-ai:codegraph-guidance\s*-->|\bmcp__codegraph__[A-Za-z0-9_-]+"
)
GUIDANCE_MARKER_RE = re.compile(r"<!--\s*(/)?gentle-ai:codegraph-guidance\s*-->")
CODEGRAPH_TOOL_RE = re.compile(r"\bmcp__codegraph__[A-Za-z0-9_-]+")
CODEGRAPH_TOOL_EXACT_RE = re.compile(r"^mcp__codegraph__[A-Za-z0-9_-]+$")
SEMVER_RE = re.compile(r"(\d+)\.(\d+)\.(\d+)")
CBM_REMEDIATION = "Run 'ai-workflow migrate-codebase-memory --dry-run' to inspect codebase-memory health."
AGENT_ENV_PREFIXES = ("ANTIGRAVITY_", "CLAUDE_CODE_")
AGENT_ENV_EXACT = frozenset({"CLAUDECODE", "AI_WORKFLOW_DELEGATED"})


class MigrateError(Exception):
    pass


class PlannedAction(NamedTuple):
    kind: str
    rel_path: str
    abs_path: Path | None
    detail: str
    existed: bool = False
    original_mode: int = 0o600
    sha256_before: str | None = None
    sha256_after: str | None = None
    new_bytes: bytes | None = None


class MigrationPlan(NamedTuple):
    home: Path
    cmd_path: str
    actions: tuple[PlannedAction, ...]

    @property
    def file_actions(self) -> list[PlannedAction]:
        return [a for a in self.actions if a.kind in ("UPDATE", "REMOVE", "MOVE_BACKUP")]

    @property
    def manual_actions(self) -> list[PlannedAction]:
        return [a for a in self.actions if a.kind == "MANUAL"]

    @property
    def config_actions(self) -> list[PlannedAction]:
        return [a for a in self.actions if a.kind == "CONFIG"]

    @property
    def manual_items(self) -> list[PlannedAction]:
        return self.manual_actions

    @property
    def needs_config_set(self) -> bool:
        return bool(self.config_actions)


def read_sqlite_snapshot(db_path: Path, query: str, params: tuple = ()) -> list[tuple]:
    """Copy db_path plus optional -wal/-shm sidecars into a 0o700 tempdir and execute a read-only query."""
    src = Path(db_path)
    with tempfile.TemporaryDirectory() as tmpdir:
        os.chmod(tmpdir, 0o700)
        dst = Path(tmpdir) / src.name
        shutil.copyfile(src, dst)
        for suffix in ("-wal", "-shm"):
            sidecar = Path(f"{src}{suffix}")
            if sidecar.is_file():
                shutil.copyfile(sidecar, Path(f"{dst}{suffix}"))
        conn = sqlite3.connect(str(dst), timeout=3.0)
        try:
            conn.execute("PRAGMA query_only = ON")
            return conn.execute(query, params).fetchall()
        finally:
            conn.close()


def _is_symlink_inside_repo(path: Path, resolved_repo: Path | None) -> bool:
    if not path.is_symlink() or resolved_repo is None:
        return False
    try:
        return path.resolve().is_relative_to(resolved_repo)
    except OSError:
        return False


def collect_codegraph_remnants(
    home: Path,
    repo_root: Path | None = None,
    *,
    planned_text: Mapping[Path, str] | None = None,
    planned_removed: set[Path] | None = None,
) -> list[str]:
    """Return human-readable hit descriptions for any retired codegraph remnants under home."""
    home_dir = Path(home)
    resolved_repo = Path(repo_root).resolve() if repo_root is not None else None
    text_ov = planned_text or {}
    rem_ov = planned_removed or set()
    hits: list[str] = []

    def _load_json_object(path: Path, label: str) -> dict | None:
        if path in text_ov:
            raw = text_ov[path]
        elif not path.is_file():
            return None
        else:
            try:
                raw = path.read_text(encoding="utf-8")
            except (OSError, UnicodeDecodeError) as exc:
                hits.append(f"{label}: unreadable or corrupt JSON ({exc})")
                return None
        try:
            data = json.loads(raw)
        except json.JSONDecodeError as exc:
            hits.append(f"{label}: unreadable or corrupt JSON ({exc})")
            return None
        if not isinstance(data, dict):
            hits.append(f"{label}: JSON root is not an object")
            return None
        return data

    cl_json = _load_json_object(home_dir / ".claude.json", "~/.claude.json")
    if cl_json is not None:
        srv = cl_json.get("mcpServers")
        if isinstance(srv, dict) and "codegraph" in srv:
            hits.append("~/.claude.json: mcpServers.codegraph")
        projects = cl_json.get("projects")
        if isinstance(projects, dict):
            for proj_key, pcfg in sorted(projects.items()):
                if isinstance(pcfg, dict):
                    psrv = pcfg.get("mcpServers")
                    if isinstance(psrv, dict) and "codegraph" in psrv:
                        hits.append(f"~/.claude.json: projects[{proj_key}].mcpServers.codegraph")

    cl_settings = _load_json_object(home_dir / ".claude" / "settings.json", "~/.claude/settings.json")
    if cl_settings is not None:
        srv = cl_settings.get("mcpServers")
        if isinstance(srv, dict) and "codegraph" in srv:
            hits.append("~/.claude/settings.json: mcpServers.codegraph")

    ag_mcp = _load_json_object(home_dir / ".gemini" / "config" / "mcp_config.json", "~/.gemini/config/mcp_config.json")
    if ag_mcp is not None:
        srv = ag_mcp.get("mcpServers")
        if isinstance(srv, dict) and "codegraph" in srv:
            hits.append("~/.gemini/config/mcp_config.json: mcpServers.codegraph")

    gentle_state = _load_json_object(home_dir / ".gentle-ai" / "state.json", "~/.gentle-ai/state.json")
    if gentle_state is not None:
        ctools = gentle_state.get("community_tools")
        if isinstance(ctools, (list, dict)) and "codegraph" in ctools:
            hits.append("~/.gentle-ai/state.json: community_tools contains 'codegraph'")

    md_dirs = (
        (home_dir / ".claude" / "agents", "~/.claude/agents"),
        (home_dir / ".gemini" / "config" / "agents", "~/.gemini/config/agents"),
        (home_dir / ".gemini" / "config" / "gentle-ai", "~/.gemini/config/gentle-ai"),
    )
    for md_dir, dir_label in md_dirs:
        if not md_dir.is_dir():
            continue
        for md_file in sorted(md_dir.glob("*.md")):
            if _is_symlink_inside_repo(md_file, resolved_repo):
                continue
            if md_file in text_ov:
                txt = text_ov[md_file]
            else:
                if not md_file.is_file():
                    continue
                try:
                    txt = md_file.read_text(encoding="utf-8")
                except (OSError, UnicodeDecodeError) as exc:
                    hits.append(f"{dir_label}/{md_file.name}: unreadable ({exc})")
                    continue
            m = CODEGRAPH_MD_RE.search(txt)
            if m:
                hits.append(f"{dir_label}/{md_file.name}: {m.group(0)}")

    if (home_dir / ".local" / "bin" / "codegraph") not in rem_ov and os.path.lexists(home_dir / ".local" / "bin" / "codegraph"):
        hits.append("~/.local/bin/codegraph")
    if (home_dir / ".codegraph") not in rem_ov and os.path.lexists(home_dir / ".codegraph"):
        hits.append("~/.codegraph")

    return hits


def disposable_home_env(tmp_home: Path) -> dict[str, str]:
    """Return subprocess env with HOME pointed at tmp_home and XDG cache/config vars stripped."""
    env = dict(os.environ)
    env["HOME"] = str(tmp_home)
    env.pop("XDG_CACHE_HOME", None)
    env.pop("XDG_CONFIG_HOME", None)
    return env


def _run_probe(argv: list[str], timeout: int, env: dict[str, str], label: str) -> tuple[subprocess.CompletedProcess[str] | None, str]:
    try:
        res = subprocess.run(argv, capture_output=True, text=True, timeout=timeout, env=env)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return None, f"{label} failed: {exc}"
    if res.returncode != 0:
        return None, f"{label} exited {res.returncode}"
    return res, ""


def probe_cbm_binary(cmd: Path, check_list_projects: bool = False) -> tuple[bool, str]:
    """Probe a codebase-memory-mcp binary using a disposable HOME (never touches real HOME/XDG)."""
    cmd_str = str(cmd)
    if not cmd_str or not os.path.isabs(cmd_str):
        return False, f"binary path must be absolute: {cmd_str!r}"
    cmd_path = Path(cmd_str)
    try:
        resolved_str = str(cmd_path.resolve())
    except OSError:
        resolved_str = cmd_str
    if "/.nvm/" in cmd_str or "/.nvm/" in resolved_str:
        return False, f"binary path uses /.nvm/: {cmd_str}"
    if not cmd_path.is_file() or not os.access(cmd_path, os.X_OK):
        return False, f"binary missing or not executable: {cmd_str}"

    with tempfile.TemporaryDirectory() as tmpdir:
        os.chmod(tmpdir, 0o700)
        env = disposable_home_env(Path(tmpdir))
        ver_res, err = _run_probe([cmd_str, "--version"], 3, env, "--version")
        if ver_res is None:
            return False, err
        ver_out = f"{ver_res.stdout or ''}\n{ver_res.stderr or ''}"
        m = SEMVER_RE.search(ver_out)
        if not m:
            return False, f"unparseable --version output: {ver_out.strip()!r}"
        ver = (int(m.group(1)), int(m.group(2)), int(m.group(3)))
        if ver < MIN_CBM_VERSION:
            min_s = ".".join(str(x) for x in MIN_CBM_VERSION)
            return False, f"version {ver[0]}.{ver[1]}.{ver[2]} < {min_s}"

        # Not `config list`: it hangs and fails while a session keeps the account daemon on another cache directory.
        cfg_res, err = _run_probe([cmd_str, "config", "--help"], 3, env, "config --help")
        if cfg_res is None or "ignore_worktrees" not in f"{cfg_res.stdout or ''}\n{cfg_res.stderr or ''}":
            return False, err or "config --help does not advertise ignore_worktrees"

        if check_list_projects:
            lp_res, err = _run_probe(
                [cmd_str, "cli", "list_projects", '{"format":"json"}'],
                10,
                env,
                "cli list_projects",
            )
            if lp_res is None:
                return False, err
            try:
                lp_data = json.loads(lp_res.stdout or "")
            except json.JSONDecodeError as exc:
                return False, f"cli list_projects invalid JSON: {exc}"
            if not isinstance(lp_data, dict) or not isinstance(lp_data.get("projects"), list):
                return False, "cli list_projects response missing projects list"

    return True, f"v{ver[0]}.{ver[1]}.{ver[2]}"


def read_ignore_worktrees(home: Path) -> str | None:
    """Read persisted ignore_worktrees from _config.db via WAL-safe snapshot ('false' if DB absent)."""
    cfg_db = Path(home) / ".cache" / "codebase-memory-mcp" / "_config.db"
    if not cfg_db.is_file():
        return "false"
    rows = read_sqlite_snapshot(cfg_db, "SELECT value FROM config WHERE key = 'ignore_worktrees'")
    if not rows or rows[0][0] is None:
        return None
    return str(rows[0][0])


def _read_cbm_mcp_command(path: Path) -> tuple[bool, object]:
    if not path.is_file():
        return False, None
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError):
        return False, None
    if not isinstance(data, dict):
        return False, None
    srv = data.get("mcpServers")
    if not isinstance(srv, dict) or "codebase-memory" not in srv:
        return False, None
    entry = srv["codebase-memory"]
    return True, entry.get("command") if isinstance(entry, dict) else None


def check_cbm_health(home: Path) -> tuple[str, str, str]:
    """Validate codebase-memory registration, binary health, and persisted ignore_worktrees."""
    home_dir = Path(home)
    ag_present, ag_cmd = _read_cbm_mcp_command(home_dir / ".gemini" / "config" / "mcp_config.json")
    cl_present, cl_cmd = _read_cbm_mcp_command(home_dir / ".claude.json")
    default_bin = home_dir / ".local" / "bin" / "codebase-memory-mcp"

    if not ag_present and not cl_present and not os.path.lexists(default_bin):
        return "PASS", "codebase-memory not configured (minimal environment)", ""

    if not ag_present or not cl_present:
        return (
            "WARN",
            f"Asymmetric codebase-memory registration (antigravity={'present' if ag_present else 'missing'}, claude={'present' if cl_present else 'missing'})",
            CBM_REMEDIATION,
        )

    if not isinstance(ag_cmd, str) or not ag_cmd.strip() or not isinstance(cl_cmd, str) or not cl_cmd.strip():
        return (
            "WARN",
            f"Invalid codebase-memory command value (antigravity={ag_cmd!r}, claude={cl_cmd!r})",
            CBM_REMEDIATION,
        )
    if not os.path.isabs(ag_cmd) or not os.path.isabs(cl_cmd):
        return (
            "WARN",
            f"codebase-memory command must be an absolute path (antigravity={ag_cmd!r}, claude={cl_cmd!r})",
            CBM_REMEDIATION,
        )
    if ag_cmd != cl_cmd:
        return (
            "WARN",
            f"Mismatched codebase-memory commands (antigravity={ag_cmd}, claude={cl_cmd})",
            CBM_REMEDIATION,
        )

    ok, detail = probe_cbm_binary(Path(ag_cmd))
    if not ok:
        return "WARN", f"codebase-memory binary unhealthy ({ag_cmd}): {detail}", CBM_REMEDIATION

    try:
        iw = read_ignore_worktrees(home_dir)
    except sqlite3.DatabaseError as exc:
        return "WARN", f"codebase-memory _config.db unreadable: {exc}", CBM_REMEDIATION
    if iw != "true":
        return "WARN", f"codebase-memory ignore_worktrees is {iw!r} (expected 'true')", CBM_REMEDIATION

    return "PASS", f"codebase-memory healthy ({ag_cmd}, {detail}, ignore_worktrees=true)", ""


def check_live_home_guard(
    home: Path,
    confirm_live_home: bool,
    *,
    real_home: Path | None = None,
    isatty: bool | None = None,
    env: Mapping[str, str] | None = None,
) -> tuple[bool, str]:
    """Enforce the unconditional two-gate live-$HOME agent guard before any target read."""
    target_home = Path(home).resolve()
    actual_home = (
        Path(real_home).resolve()
        if real_home is not None
        else Path(pwd.getpwuid(os.getuid()).pw_dir).resolve()
    )
    if target_home != actual_home:
        return True, ""

    env_map = os.environ if env is None else env
    offending = sorted(
        k
        for k, v in env_map.items()
        if v
        and (
            k in AGENT_ENV_EXACT
            or any(k.startswith(prefix) for prefix in AGENT_ENV_PREFIXES)
        )
    )
    tty_ok = sys.stdin.isatty() if isatty is None else bool(isatty)

    reasons: list[str] = []
    if offending:
        reasons.append(f"agent env: {', '.join(offending)}")
    if not tty_ok:
        reasons.append("non-TTY stdin")
    if reasons:
        return (
            False,
            f"MIGRATE_ERROR: live $HOME --apply is human-only; agent environment or non-TTY stdin rejected ({'; '.join(reasons)})",
        )

    if not confirm_live_home:
        return False, "MIGRATE_ERROR: pass --confirm-live-home to confirm live $HOME migration"

    return True, ""


class _MigrateArgumentParser(argparse.ArgumentParser):
    def error(self, message: str) -> None:
        print(f"USAGE_ERROR: {message}", file=sys.stderr)
        raise SystemExit(2)


def build_parser() -> argparse.ArgumentParser:
    parser = _MigrateArgumentParser(
        prog="ai-workflow migrate-codebase-memory",
        allow_abbrev=False,
        description="Migrate retired codegraph configs to codebase-memory-mcp.",
    )
    parser.add_argument("--dry-run", action="store_true", help="Plan migration without writing files.")
    parser.add_argument("--apply", action="store_true", help="Apply migration with backups and rollback.")
    parser.add_argument(
        "--binary",
        default=None,
        help="Path to codebase-memory-mcp binary (default: $HOME/.local/bin/codebase-memory-mcp).",
    )
    parser.add_argument(
        "--backup-dir",
        default=None,
        help="Backup directory path (default: $HOME/.ai-setup-backup/codebase-memory-<YYYYmmdd-HHMMSS>).",
    )
    parser.add_argument(
        "--confirm-live-home",
        action="store_true",
        help="Required human confirmation when --apply targets real $HOME on a TTY.",
    )
    return parser


def parse_args(argv: Sequence[str] | None = None) -> argparse.Namespace:
    parser = build_parser()
    args = parser.parse_args(argv)
    if args.dry_run == args.apply:
        parser.error("specify exactly one of --dry-run or --apply")
    return args


def _strip_codegraph_guidance(text: str) -> tuple[str, bool]:
    depth, open_start, spans = 0, -1, []
    for m in GUIDANCE_MARKER_RE.finditer(text):
        if m.group(1):
            if depth != 1: return text, False
            depth = 0; spans.append((open_start, m.end()))
        else:
            if depth != 0: return text, False
            depth, open_start = 1, m.start()
    if depth != 0 or not spans:
        return text, depth == 0
    out, pos = [], 0
    for start, end in spans:
        if end < len(text) and text[end] == "\n": end += 1
        if start > pos and text[start - 1] == "\n" and end < len(text) and text[end] == "\n": start -= 1
        out.append(text[pos:start]); pos = end
    return "".join(out) + text[pos:], True


def _expand_cbm_tools(items: Sequence[str]) -> list[str]:
    out, seen = [], set()
    for tok in (r.strip() for r in items if r.strip()):
        for e in ([f"mcp__codebase-memory__{t}" for t in CBM_READONLY_TOOLS] if CODEGRAPH_TOOL_EXACT_RE.match(tok) else [tok]):
            if e not in seen: seen.add(e); out.append(e)
    return out


def _replace_claude_frontmatter_tools(text: str) -> str:
    end_idx = text.find("\n---", 4) if text.startswith("---\n") else -1
    if end_idx == -1 or (end_idx + 4 < len(text) and text[end_idx + 4] not in ("\n", "\r")):
        return text
    fm_lines, new_fm, i = text[4:end_idx].splitlines(keepends=True), [], 0
    while i < len(fm_lines):
        line = fm_lines[i]
        m = re.match(r"^(\s*tools\s*:\s*)(.*?)(\r?\n?)$", line)
        if not m: new_fm.append(line); i += 1; continue
        prefix, val, nl = m.groups()
        if val.strip():
            if CODEGRAPH_TOOL_RE.search(val):
                brk = val.strip().startswith("[") and val.strip().endswith("]")
                joined = ", ".join(_expand_cbm_tools((val.strip()[1:-1] if brk else val).split(",")))
                new_fm.append(f"{prefix}[{joined}]{nl}" if brk else f"{prefix}{joined}{nl}")
            else:
                new_fm.append(line)
            i += 1; continue
        j = i + 1
        while j < len(fm_lines) and re.match(r"^\s+-\s+\S", fm_lines[j]): j += 1
        block = fm_lines[i + 1 : j]
        new_fm.append(line)
        if block and any(CODEGRAPH_TOOL_RE.search(b) for b in block):
            indent = re.match(r"^(\s*-\s+)", block[0]).group(1)  # type: ignore[union-attr]
            new_fm.extend(f"{indent}{e}\n" for e in _expand_cbm_tools([re.sub(r"^\s*-\s+", "", b).strip() for b in block]))
        else:
            new_fm.extend(block)
        i = j
    return "---\n" + "".join(new_fm) + text[end_idx:]


def _read_json_strict(path: Path, rel_path: str) -> tuple[bool, int, str | None, dict]:
    if not os.path.lexists(path): return False, 0o600, None, {}
    try:
        raw, mode = path.read_bytes(), path.lstat().st_mode & 0o777
        data = json.loads(raw.decode("utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise MigrateError(f"{rel_path}: unreadable, invalid UTF-8, or malformed JSON ({exc})") from exc
    if not isinstance(data, dict): raise MigrateError(f"{rel_path}: JSON root must be an object")
    return True, mode, hashlib.sha256(raw).hexdigest(), data


def _upsert_cbm_mcp(data: dict, rel_path: str, cmd_path: str) -> None:
    srv = data.setdefault("mcpServers", {})
    if not isinstance(srv, dict): raise MigrateError(f"{rel_path}: mcpServers must be an object")
    ex = srv.get("codebase-memory")
    entry: dict[str, object] = {"command": cmd_path, "args": []}
    if isinstance(ex, dict) and isinstance(ex.get("env"), dict): entry["env"] = dict(ex["env"])
    srv["codebase-memory"] = entry; srv.pop("codegraph", None)


def plan_migration(home: Path, binary: Path, repo_root: Path | None = None) -> MigrationPlan:
    """Two-phase preflight planner with post-plan remnant self-verification (zero writes)."""
    home_dir, cmd_path = Path(home), str(Path(binary).absolute())
    resolved_repo = Path(repo_root).resolve() if repo_root is not None else None
    actions, manual_labels = [], set()

    def _add_manual(rel: str, path: Path | None, detail: str, existed: bool = False, mode: int = 0o600, sha: str | None = None) -> None:
        manual_labels.add(f"~/{rel}")
        actions.append(PlannedAction("MANUAL", rel, path, detail, existed, mode, sha))

    def _plan_json(rel: str, mutate_fn, *, create: bool, detail: str) -> None:
        path = home_dir / rel
        if path.is_symlink():
            if _is_symlink_inside_repo(path, resolved_repo): actions.append(PlannedAction("NOOP", rel, path, "repo-owned symlink"))
            else: _add_manual(rel, path, "symlink outside repo_root")
            return
        if not create and not os.path.lexists(path): return
        existed, mode, sha_b, orig = _read_json_strict(path, rel)
        upd = copy.deepcopy(orig); mutate_fn(upd)
        if existed and upd == orig:
            actions.append(PlannedAction("NOOP", rel, path, "already migrated", True, mode, sha_b, sha_b))
            return
        nb = (json.dumps(upd, indent=2) + "\n").encode("utf-8")
        actions.append(PlannedAction("UPDATE", rel, path, detail, existed, mode, sha_b, hashlib.sha256(nb).hexdigest(), nb))

    def _mut_claude(d: dict) -> None:
        _upsert_cbm_mcp(d, ".claude.json", cmd_path)
        for pcfg in (d.get("projects") or {}).values() if isinstance(d.get("projects"), dict) else ():
            if isinstance(pcfg, dict) and isinstance(pcfg.get("mcpServers"), dict): pcfg["mcpServers"].pop("codegraph", None)

    def _mut_state(d: dict) -> None:
        ct = d.get("community_tools")
        if isinstance(ct, list) and "codegraph" in ct: d["community_tools"] = [x for x in ct if x != "codegraph"]
        elif isinstance(ct, dict) and "codegraph" in ct: del ct["codegraph"]

    _plan_json(".gemini/config/mcp_config.json", lambda d: _upsert_cbm_mcp(d, ".gemini/config/mcp_config.json", cmd_path), create=True, detail=f"set codebase-memory.command={cmd_path}, remove codegraph")
    _plan_json(".claude.json", _mut_claude, create=True, detail=f"set codebase-memory.command={cmd_path}, remove codegraph")
    _plan_json(".gentle-ai/state.json", _mut_state, create=False, detail="remove codegraph from community_tools")

    sp = home_dir / ".claude/settings.json"
    if os.path.lexists(sp):
        if sp.is_symlink() and not _is_symlink_inside_repo(sp, resolved_repo):
            _add_manual(".claude/settings.json", sp, "symlink outside repo_root")
        elif sp.is_file():
            sdata = _read_json_strict(sp, ".claude/settings.json")[3]
            if isinstance(sdata.get("mcpServers"), dict) and "codegraph" in sdata["mcpServers"]:
                _add_manual(".claude/settings.json", sp, "protected file contains mcpServers.codegraph")

    for rel_dir, rewrite_tools in ((".claude/agents", True), (".gemini/config/agents", False), (".gemini/config/gentle-ai", False)):
        md_dir = home_dir / rel_dir
        if not md_dir.is_dir(): continue
        ledger = md_dir / ".gentle-ai-native-agent-ownership.json"
        if os.path.lexists(ledger):
            actions.append(PlannedAction("NOOP", f"{rel_dir}/.gentle-ai-native-agent-ownership.json", ledger, "ownership ledger preserved"))
        for md_file in sorted(md_dir.glob("*.md")):
            rel = f"{rel_dir}/{md_file.name}"
            if md_file.is_symlink():
                if not _is_symlink_inside_repo(md_file, resolved_repo): _add_manual(rel, md_file, "symlink outside repo_root")
                continue
            if not md_file.is_file(): continue
            try:
                raw, mode = md_file.read_bytes(), md_file.lstat().st_mode & 0o777
                text = raw.decode("utf-8")
            except (OSError, UnicodeDecodeError) as exc:
                raise MigrateError(f"{rel}: unreadable or invalid UTF-8 ({exc})") from exc
            sha_b = hashlib.sha256(raw).hexdigest()
            stripped, balanced = _strip_codegraph_guidance(text)
            if not balanced:
                _add_manual(rel, md_file, "unbalanced codegraph-guidance markers", True, mode, sha_b)
                continue
            upd_text = _replace_claude_frontmatter_tools(stripped) if rewrite_tools else stripped
            if upd_text == text:
                actions.append(PlannedAction("NOOP", rel, md_file, "no changes", True, mode, sha_b, sha_b))
            else:
                nb = upd_text.encode("utf-8")
                actions.append(PlannedAction("UPDATE", rel, md_file, "strip codegraph guidance / update tools", True, mode, sha_b, hashlib.sha256(nb).hexdigest(), nb))

    for kind, rel, detail in (("REMOVE", ".local/bin/codegraph", "remove retired codegraph binary"), ("MOVE_BACKUP", ".codegraph", "move retired .codegraph directory to backup")):
        if os.path.lexists(home_dir / rel): actions.append(PlannedAction(kind, rel, home_dir / rel, detail, True))
    try:
        iw = read_ignore_worktrees(home_dir)
    except (sqlite3.DatabaseError, OSError) as exc:
        raise MigrateError(f".cache/codebase-memory-mcp/_config.db: unreadable ({exc})") from exc
    cfg_db = home_dir / ".cache/codebase-memory-mcp/_config.db"
    actions.append(PlannedAction("CONFIG" if iw != "true" else "NOOP", ".cache/codebase-memory-mcp/_config.db", cfg_db, "ignore_worktrees=true"))

    planned_text = {a.abs_path: a.new_bytes.decode("utf-8") for a in actions if a.kind == "UPDATE" and a.abs_path and a.new_bytes is not None}
    planned_removed = {a.abs_path for a in actions if a.kind in ("REMOVE", "MOVE_BACKUP") and a.abs_path}
    for hit in collect_codegraph_remnants(home_dir, repo_root=repo_root, planned_text=planned_text, planned_removed=planned_removed):
        hit_label = hit.split(":", 1)[0].strip()
        if hit_label not in manual_labels: _add_manual(hit_label.removeprefix("~/"), None, f"post-plan remnant: {hit}")
    return MigrationPlan(home=home_dir, cmd_path=cmd_path, actions=tuple(actions))


CONFIG_DB_RELS = (
    ".cache/codebase-memory-mcp/_config.db",
    ".cache/codebase-memory-mcp/_config.db-wal",
    ".cache/codebase-memory-mcp/_config.db-shm",
)


def _mkdir_0700(root: Path, sub: Path | None = None) -> Path:
    root.mkdir(parents=True, exist_ok=True)
    os.chmod(root, 0o700)
    cur = root
    for part in (sub.parts if sub is not None else ()):
        cur = cur / part
        cur.mkdir(exist_ok=True)
        os.chmod(cur, 0o700)
    return cur


def _write_0600_bytes(dst: Path, data: bytes) -> None:
    fd = os.open(str(dst), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "wb") as f:
        f.write(data)
    os.chmod(dst, 0o600)


def _backup_and_manifest(plan: MigrationPlan, backup_dir: Path) -> dict[str, dict[str, object]]:
    files_root = _mkdir_0700(_mkdir_0700(backup_dir), Path("files"))
    entries: list[dict[str, object]] = []
    by_rel: dict[str, dict[str, object]] = {}

    def _rec(rel: str, kind: str, existed: bool, mode: int, link_target: str | None = None, sha_b: str | None = None, sha_a: str | None = None) -> None:
        entry: dict[str, object] = {
            "rel_path": rel, "kind": kind, "existed": existed, "mode": mode,
            "link_target": link_target, "sha256_before": sha_b, "sha256_after": sha_a,
        }
        entries.append(entry)
        by_rel[rel] = entry

    for act in plan.file_actions:
        if act.kind == "UPDATE":
            if act.existed and act.abs_path is not None:
                _mkdir_0700(files_root, Path(act.rel_path).parent)
                _write_0600_bytes(files_root / act.rel_path, act.abs_path.read_bytes())
            _rec(act.rel_path, "file", act.existed, act.original_mode, None, act.sha256_before, act.sha256_after)
        elif act.kind == "REMOVE" and act.abs_path is not None:
            p, mode = act.abs_path, act.abs_path.lstat().st_mode & 0o777
            if p.is_symlink():
                _rec(act.rel_path, "symlink", True, mode, os.readlink(p))
            else:
                raw = p.read_bytes()
                _mkdir_0700(files_root, Path(act.rel_path).parent)
                _write_0600_bytes(files_root / act.rel_path, raw)
                _rec(act.rel_path, "file", True, mode, None, hashlib.sha256(raw).hexdigest())
        elif act.kind == "MOVE_BACKUP" and act.abs_path is not None:
            p = act.abs_path
            is_sym = p.is_symlink()
            kind = "symlink" if is_sym else ("dir" if p.is_dir() else "file")
            _rec(act.rel_path, kind, True, p.lstat().st_mode & 0o777, os.readlink(p) if is_sym else None)

    if plan.needs_config_set:
        for rel in CONFIG_DB_RELS:
            p = plan.home / rel
            if p.is_file():
                raw = p.read_bytes()
                _mkdir_0700(files_root, Path(rel).parent)
                _write_0600_bytes(files_root / rel, raw)
                _rec(rel, "file", True, p.lstat().st_mode & 0o777, None, hashlib.sha256(raw).hexdigest())
            else:
                _rec(rel, "file", False, 0o600)

    manifest = {
        "schema_version": 1, "home": str(plan.home), "binary": plan.cmd_path,
        "created_at": datetime.datetime.now(datetime.timezone.utc).isoformat(), "entries": entries,
    }
    _write_0600_bytes(backup_dir / "manifest.json", (json.dumps(manifest, indent=2) + "\n").encode("utf-8"))
    return by_rel


def _atomic_replace_checked(act: PlannedAction) -> None:
    assert act.abs_path is not None and act.new_bytes is not None
    target = act.abs_path
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp_path: str | None = None
    try:
        with tempfile.NamedTemporaryFile(dir=target.parent, prefix=f".{target.name}.tmp.", delete=False) as tf:
            tmp_path = tf.name
            tf.write(act.new_bytes)
            tf.flush()
        os.chmod(tmp_path, act.original_mode)
        if act.existed:
            if not target.is_file() or hashlib.sha256(target.read_bytes()).hexdigest() != act.sha256_before:
                raise MigrateError(f"pre-replace TOCTOU mismatch on {act.rel_path}")
        elif os.path.lexists(target):
            raise MigrateError(f"pre-replace TOCTOU mismatch on {act.rel_path}: file created concurrently")
        os.replace(tmp_path, target)
        tmp_path = None
    finally:
        if tmp_path is not None:
            try:
                os.unlink(tmp_path)
            except OSError:
                pass


def _handle_sigterm(_signum: int, _frame: object) -> None:
    raise SystemExit(143)


def _atomic_restore_file(src: Path, dst: Path, mode: int) -> None:
    data = src.read_bytes()
    dst.parent.mkdir(parents=True, exist_ok=True)
    tmp_path: str | None = None
    try:
        with tempfile.NamedTemporaryFile(dir=dst.parent, prefix=f".{dst.name}.rb.", delete=False) as tf:
            tmp_path = tf.name
            tf.write(data)
            tf.flush()
        os.chmod(tmp_path, mode)
        os.replace(tmp_path, dst)
        tmp_path = None
    finally:
        if tmp_path is not None:
            try:
                os.unlink(tmp_path)
            except OSError:
                pass


def _rollback_applied(
    home: Path,
    backup_dir: Path,
    applied_records: Sequence[Mapping[str, object]],
    config_backup_records: Sequence[Mapping[str, object]],
) -> None:
    files_root = backup_dir / "files"
    for rec in reversed(config_backup_records):
        rel = str(rec["rel_path"])
        target = home / rel
        try:
            if rec["existed"]:
                _atomic_restore_file(files_root / rel, target, int(rec["mode"]))  # type: ignore[arg-type]
            elif os.path.lexists(target):
                os.unlink(target)
        except OSError as rerr:
            print(f"MIGRATE_ROLLBACK_FAILED: {rel} ({rerr})", file=sys.stderr)

    for rec in reversed(applied_records):
        rel = str(rec["rel_path"])
        kind = str(rec["kind"])
        existed = bool(rec["existed"])
        mode = int(rec["mode"])  # type: ignore[arg-type]
        link_target = rec.get("link_target")
        sha_after = rec.get("sha256_after")
        target = home / rel
        try:
            if kind == "dir":
                src = files_root / rel
                if os.path.lexists(src):
                    if os.path.lexists(target):
                        print(f"MIGRATE_ROLLBACK_CONFLICT: {rel}", file=sys.stderr)
                        continue
                    target.parent.mkdir(parents=True, exist_ok=True)
                    shutil.move(str(src), str(target))
            elif kind == "symlink":
                if isinstance(link_target, str):
                    if os.path.lexists(target):
                        print(f"MIGRATE_ROLLBACK_CONFLICT: {rel}", file=sys.stderr)
                        continue
                    target.parent.mkdir(parents=True, exist_ok=True)
                    os.symlink(link_target, target)
            elif kind == "file":
                if sha_after is not None:
                    if existed:
                        if target.is_file():
                            if hashlib.sha256(target.read_bytes()).hexdigest() != sha_after:
                                print(f"MIGRATE_ROLLBACK_CONFLICT: {rel}", file=sys.stderr)
                                continue
                        elif os.path.lexists(target):
                            print(f"MIGRATE_ROLLBACK_CONFLICT: {rel}", file=sys.stderr)
                            continue
                        _atomic_restore_file(files_root / rel, target, mode)
                    else:
                        if target.is_file():
                            if hashlib.sha256(target.read_bytes()).hexdigest() == sha_after:
                                os.unlink(target)
                            else:
                                print(f"MIGRATE_ROLLBACK_CONFLICT: {rel}", file=sys.stderr)
                        elif os.path.lexists(target):
                            print(f"MIGRATE_ROLLBACK_CONFLICT: {rel}", file=sys.stderr)
                else:
                    if os.path.lexists(target):
                        print(f"MIGRATE_ROLLBACK_CONFLICT: {rel}", file=sys.stderr)
                        continue
                    _atomic_restore_file(files_root / rel, target, mode)
        except OSError as rerr:
            print(f"MIGRATE_ROLLBACK_FAILED: {rel} ({rerr})", file=sys.stderr)


def apply_migration(home: Path, binary: Path, backup_dir: Path, repo_root: Path | None = None) -> int:
    """Execute behavioral binary preflight, 0o700/0o600 backups, and mode-preserving atomic --apply."""
    ok, detail = probe_cbm_binary(binary, check_list_projects=True)
    if not ok:
        print(f"MIGRATE_ERROR: binary preflight failed ({binary}): {detail}", file=sys.stderr)
        return 1
    try:
        plan = plan_migration(home, binary, repo_root=repo_root)
    except MigrateError as exc:
        print(f"MIGRATE_ERROR: {exc}", file=sys.stderr)
        return 1
    if plan.manual_items:
        for act in plan.manual_items:
            print(f"MANUAL: {act.rel_path} ({act.detail})", file=sys.stderr)
        print(f"MIGRATE_MANUAL_REQUIRED: {len(plan.manual_items)} manual item(s) block --apply", file=sys.stderr)
        return 1
    if not plan.file_actions and not plan.needs_config_set:
        print("STATUS: OK (0 changes)")
        return 0

    entries_by_rel = _backup_and_manifest(plan, backup_dir)
    files_root = backup_dir / "files"
    applied_records: list[dict[str, object]] = []
    config_backup_records: list[dict[str, object]] = []
    prev_sigterm = signal.signal(signal.SIGTERM, _handle_sigterm)
    try:
        for act in plan.file_actions:
            if act.kind == "UPDATE":
                _atomic_replace_checked(act)
                applied_records.append(entries_by_rel[act.rel_path])
            elif act.kind == "REMOVE" and act.abs_path is not None and os.path.lexists(act.abs_path):
                os.unlink(act.abs_path)
                applied_records.append(entries_by_rel[act.rel_path])
            elif act.kind == "MOVE_BACKUP" and act.abs_path is not None and os.path.lexists(act.abs_path):
                _mkdir_0700(files_root, Path(act.rel_path).parent)
                shutil.move(str(act.abs_path), str(files_root / act.rel_path))
                applied_records.append(entries_by_rel[act.rel_path])
            print(f"{act.kind}: {act.rel_path} ({act.detail})")
        if plan.needs_config_set:
            config_backup_records = [entries_by_rel[rel] for rel in CONFIG_DB_RELS]
            res = subprocess.run(
                [plan.cmd_path, "config", "set", "ignore_worktrees", "true"],
                capture_output=True, text=True, timeout=5, env=disposable_home_env(plan.home),
            )
            if res.returncode != 0:
                raise MigrateError(f"config set ignore_worktrees true exited {res.returncode}: {(res.stderr or res.stdout).strip()}")
            print("CONFIG: .cache/codebase-memory-mcp/_config.db (ignore_worktrees=true)")
    except BaseException as exc:
        _rollback_applied(plan.home, backup_dir, applied_records, config_backup_records)
        reason = f"SystemExit({exc.code})" if isinstance(exc, SystemExit) else (str(exc) or type(exc).__name__)
        print(f"MIGRATE_ROLLBACK: {reason}", file=sys.stderr)
        return 1
    finally:
        signal.signal(signal.SIGTERM, prev_sigterm)

    total = len(plan.file_actions) + (1 if plan.needs_config_set else 0)
    print(f"BACKUP: {backup_dir}\nSTATUS: OK ({total} changes)")
    return 0


def main(argv: Sequence[str] | None = None) -> int:
    try:
        args = parse_args(argv)
    except SystemExit as exc:
        return exc.code if isinstance(exc.code, int) else 1

    home = Path(os.environ.get("HOME") or pwd.getpwuid(os.getuid()).pw_dir)

    if args.apply:
        ok, err = check_live_home_guard(home, args.confirm_live_home)
        if not ok:
            print(err, file=sys.stderr)
            return 1

    binary = (
        Path(args.binary)
        if args.binary is not None
        else home / ".local" / "bin" / "codebase-memory-mcp"
    )
    backup_dir = (
        Path(args.backup_dir)
        if args.backup_dir is not None
        else home / ".ai-setup-backup" / f"codebase-memory-{datetime.datetime.now().strftime('%Y%m%d-%H%M%S')}"
    )
    repo_root = Path(__file__).resolve().parents[2]

    if args.apply:
        return apply_migration(home, binary, backup_dir, repo_root=repo_root)

    try:
        plan = plan_migration(home, binary, repo_root=repo_root)
    except MigrateError as exc:
        print(f"MIGRATE_ERROR: {exc}", file=sys.stderr)
        return 1

    probe_cbm_binary(Path(plan.cmd_path), check_list_projects=False)
    for act in plan.actions:
        print(f"{act.kind}: {act.rel_path} ({act.detail})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
