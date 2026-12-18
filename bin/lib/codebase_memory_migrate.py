#!/usr/bin/env python3
"""Shared codebase-memory constants, WAL-safe SQLite snapshot reader, and retired codegraph discovery."""

from __future__ import annotations

import argparse
import datetime
import json
import os
import pwd
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile
from collections.abc import Mapping, Sequence
from pathlib import Path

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
SEMVER_RE = re.compile(r"(\d+)\.(\d+)\.(\d+)")
CBM_REMEDIATION = "Run 'ai-workflow migrate-codebase-memory --dry-run' to inspect codebase-memory health."
AGENT_ENV_PREFIXES = ("ANTIGRAVITY_", "CLAUDE_CODE_")
AGENT_ENV_EXACT = frozenset({"CLAUDECODE", "AI_WORKFLOW_DELEGATED"})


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


def collect_codegraph_remnants(home: Path, repo_root: Path | None = None) -> list[str]:
    """Return human-readable hit descriptions for any retired codegraph remnants under home."""
    home_dir = Path(home)
    resolved_repo = Path(repo_root).resolve() if repo_root is not None else None
    hits: list[str] = []

    def _load_json_object(path: Path, label: str) -> dict | None:
        if not path.is_file():
            return None
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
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
            if md_file.is_symlink() and resolved_repo is not None:
                try:
                    if md_file.resolve().is_relative_to(resolved_repo):
                        continue
                except OSError:
                    pass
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

    if os.path.lexists(home_dir / ".local" / "bin" / "codegraph"):
        hits.append("~/.local/bin/codegraph")
    if os.path.lexists(home_dir / ".codegraph"):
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

        cfg_res, err = _run_probe([cmd_str, "config", "list"], 3, env, "config list")
        if cfg_res is None or "ignore_worktrees" not in (cfg_res.stdout or ""):
            return False, err or "config list does not advertise ignore_worktrees"

        if check_list_projects:
            lp_res, err = _run_probe([cmd_str, "cli", "list_projects", "{}"], 5, env, "cli list_projects")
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

    _binary = (
        Path(args.binary)
        if args.binary is not None
        else home / ".local" / "bin" / "codebase-memory-mcp"
    )
    _backup_dir = (
        Path(args.backup_dir)
        if args.backup_dir is not None
        else home / ".ai-setup-backup" / f"codebase-memory-{datetime.datetime.now().strftime('%Y%m%d-%H%M%S')}"
    )
    _ = (_binary, _backup_dir)

    if args.dry_run:
        print("NOOP: migrate-codebase-memory planner not yet implemented")
        return 0

    print("MIGRATE_ERROR: not yet implemented", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
