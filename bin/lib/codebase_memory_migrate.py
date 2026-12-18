#!/usr/bin/env python3
"""Shared codebase-memory constants, WAL-safe SQLite snapshot reader, and retired codegraph discovery."""

from __future__ import annotations

import json
import os
import re
import shutil
import sqlite3
import tempfile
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
