#!/usr/bin/env python3
"""Read-only environment and project health checker (Spec 002 / A-05 / D-03)."""

from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent.parent
sys.path.insert(0, str(SCRIPT_DIR))
import codebase_memory_migrate  # noqa: E402
import secret_scan  # noqa: E402
import tool_compat  # noqa: E402

CONFLICTING_PLUGINS = (
    "superpowers@anthropic-plugin-directory",
    "mattpocock-skills@claude-plugins-official",
)
REQUIRED_VERBS = (
    "setup",
    "lint",
    "fmt",
    "test",
    "test-diff",
    "build",
    "scan",
    "e2e",
    "release",
    "doctor",
)


def make_check(check_id: str, status: str, message: str, fix: str = "") -> dict[str, str]:
    item = {"id": check_id, "status": status, "message": message}
    if fix:
        item["remediation"] = fix
    return item


def load_json_checked(path: Path, check_id: str, optional: bool = False) -> tuple[dict | None, dict[str, str] | None]:
    if not path.exists():
        if optional:
            return None, make_check(check_id, "WARN", f"Optional config absent: {path}")
        return None, make_check(check_id, "FAIL", f"Required config missing: {path}")
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(data, dict):
            return None, make_check(check_id, "FAIL", f"Config root is not a JSON object: {path}")
        return data, None
    except (OSError, json.JSONDecodeError) as exc:
        return None, make_check(check_id, "FAIL", f"Malformed JSON in {path}: {exc}")


def _disabled_ag_plugins(home: Path) -> set[str]:
    cfg_path = home / ".gemini" / "config" / "config.json"
    if not cfg_path.is_file():
        return set()
    try:
        data = json.loads(cfg_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return set()
    if not isinstance(data, dict):
        return set()
    plugins = data.get("plugins")
    if not isinstance(plugins, dict):
        return set()
    return {
        str(name)
        for name, pcfg in plugins.items()
        if isinstance(pcfg, dict) and pcfg.get("enabled") is False
    }


UPGRADE_PLAYBOOK = "docs/playbooks/third-party-upgrades.md"
VERSION_TIMEOUT = 5.0


def check_tool_versions(repo_root: Path) -> dict[str, str]:
    """TOOL-COMPAT (S27.5a): installed versions only; `ai-workflow compat` runs the contract probes."""
    fix = f"Run 'ai-workflow compat' and follow {UPGRADE_PLAYBOOK}."
    policy = repo_root / "policies" / tool_compat.CONTRACTS_FILE
    try:
        data, errors = tool_compat.load_policy(policy, repo_root, tool_compat.contract_errors)
        if errors:
            return make_check("TOOL-COMPAT", "WARN", f"policy unavailable: {policy.name}: {errors[0]}", fix)
        results = tool_compat.installed_versions(data["tools"], VERSION_TIMEOUT)
    except Exception as exc:
        return make_check("TOOL-COMPAT", "WARN", f"Unable to check tool versions: {exc}", fix)
    drift = [f"{r.tool}: {r.detail}" for r in results if r.status in ("WARN", "FAIL")]
    if drift:
        return make_check("TOOL-COMPAT", "WARN", f"Tool version drift: {'; '.join(drift)}", fix)
    found = ", ".join(f"{r.tool} {r.detail}" for r in results if r.status == "PASS") or "none"
    missing = ", ".join(r.tool for r in results if r.status == "SKIP")
    return make_check("TOOL-COMPAT", "PASS", f"Tool versions: {found}" + (f"; not installed: {missing}" if missing else ""))


def main_checkout(repo_root: Path) -> Path | None:
    """The main checkout of a linked git worktree, or None when repo_root is not one."""
    try:
        git_dir = Path((repo_root / ".git").read_text(encoding="utf-8").removeprefix("gitdir:").strip())
        common = (git_dir / (git_dir / "commondir").read_text(encoding="utf-8").strip()).resolve()
    except (OSError, ValueError):  # a directory in the main checkout, or no repository at all
        return None
    return common.parent if common.name == ".git" else None


def symlink_drift(path: Path, source: str, roots: list[Path]) -> str:
    if not os.path.lexists(path):
        return ""
    if path.exists() and any(path.resolve() == (root / source).resolve() for root in roots):
        return ""
    if path.is_symlink():
        return f"points to {os.readlink(path)}"
    if path.is_dir():
        return "replaced by a directory"
    original = roots[0] / source
    return "" if original.is_file() and path.read_bytes() == original.read_bytes() else "replaced by another file"


def ledger_drift(ledger: Path, patched: dict[str, str]) -> tuple[dict[str, str], int]:
    """Return file name -> problem ("" is the ledger itself), and how many files have intended local edits."""
    try:
        data = json.loads(ledger.read_text(encoding="utf-8"))
        files = data["files"]
        valid = data["version"] == 1 and isinstance(files, dict) and all(
            isinstance(digest, str) and name and "/" not in name and ".." not in name for name, digest in files.items()
        )
    except (OSError, ValueError, KeyError, TypeError):
        valid = False
    if not valid:
        return {"": "malformed ledger"}, 0
    drift: dict[str, str] = {}
    edited = 0
    for name, digest in sorted(files.items()):
        file = ledger.parent / name
        if not file.is_file():
            drift[name] = "missing"
        elif hashlib.sha256(file.read_bytes()).hexdigest() != digest:
            if name in patched:
                edited += 1
            else:
                drift[name] = "differs from its ledger"
    return drift, edited


def json_state_drift(path: Path, expect: dict[str, object]) -> str:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return "malformed JSON"
    if not isinstance(data, dict):
        return "malformed JSON"
    wrong = [k for k, want in expect.items() if k not in data or json.dumps(data[k]) != json.dumps(want)]
    return f"unexpected {', '.join(wrong)}" if wrong else ""


def check_ownership(home: Path, repo_root: Path) -> dict[str, str]:
    """OWNERSHIP (S27.5b): compare HOME with policies/ownership.json. It never repairs anything."""
    policy = repo_root / "policies" / tool_compat.OWNERSHIP_FILE
    fix = f"For managed links run 'ai-workflow sync-links --dry-run'; for vendor files follow {UPGRADE_PLAYBOOK}."
    drift: list[str] = []
    edited = 0
    try:
        data, errors = tool_compat.load_policy(policy, repo_root, tool_compat.ownership_errors)
        if errors:
            return make_check("OWNERSHIP", "WARN", f"policy unavailable: {policy.name}: {errors[0]}", fix)
        roots = [repo_root, *filter(None, [main_checkout(repo_root)])]
        for surface in data["surfaces"]:
            shown, kind = surface["path"], surface["kind"]
            path = home / shown[2:]
            if kind == "symlink":
                links = [(shown, surface["source"])]
                if shown.endswith("/*"):
                    parent = surface["source"][:-2]
                    names = sorted(d.name for d in (repo_root / parent).iterdir() if d.is_dir())
                    links = [(f"{shown[:-2]}/{name}", f"{parent}/{name}") for name in names]
                found = {link: symlink_drift(home / link[2:], source, roots) for link, source in links}
            elif not os.path.lexists(path):
                continue
            elif kind == "ledger":
                problems, count = ledger_drift(path, surface["locally_patched"])
                edited += count
                found = {f"{os.path.dirname(shown)}/{name}" if name else shown: why for name, why in problems.items()}
            elif kind == "json-state":
                found = {shown: json_state_drift(path, surface["expect"])}
            else:  # shared and vendor entries are documentation
                continue
            drift += [f"{where} ({why})" for where, why in found.items() if why]
    except Exception as exc:
        return make_check("OWNERSHIP", "WARN", f"Unable to check path ownership: {exc}", fix)
    note = f"{edited} locally patched vendor file(s)"
    if drift:
        return make_check("OWNERSHIP", "WARN", f"Ownership drift: {'; '.join(drift)}; {note}", fix)
    return make_check("OWNERSHIP", "PASS", f"Managed paths and vendor ledgers match {policy.name}; {note}")


def run_global_checks(home: Path, repo_root: Path) -> list[dict[str, str]]:
    checks: list[dict[str, str]] = []

    # 1. Fixed allowlist secret scan (D-03) — never walks transcripts/caches
    allowlisted_configs = [
        home / ".gemini" / "config" / "mcp_config.json",
        home / ".gemini" / "config" / "hooks.json",
        home / ".claude" / "settings.json",
        home / ".claude.json",
        home / ".gentle-ai" / "state.json",
        repo_root / "GLOBAL_RULES.md",
    ]
    rules_dir = repo_root / "rules"
    if rules_dir.is_dir():
        allowlisted_configs.extend(sorted(rules_dir.glob("*.md")))
    secret_hits: list[dict[str, object]] = []
    for cfg in allowlisted_configs:
        if cfg.is_file():
            secret_hits.extend(secret_scan.scan_file(cfg, display_path=str(cfg)))
    if secret_hits:
        locs = ", ".join(f"{h['file']}:{h['line']}({h['key']})" for h in secret_hits)
        checks.append(
            make_check(
                "D-03",
                "FAIL",
                f"Literal secret pattern(s) detected in agent config (values redacted): {locs}",
                "Move secrets to environment variables or a secret manager and rotate exposed keys.",
            )
        )
    else:
        checks.append(make_check("D-03", "PASS", "Zero literal secret patterns in allowlisted agent configs"))

    # 2. Validate JSON configs & routers (P-02)
    claude_settings, err = load_json_checked(home / ".claude" / "settings.json", "CFG-CLAUDE-SETTINGS", optional=True)
    if err:
        checks.append(err)
    elif claude_settings is not None:
        enabled = claude_settings.get("enabledPlugins", {})
        if not isinstance(enabled, dict):
            checks.append(make_check("P-02", "FAIL", "enabledPlugins in ~/.claude/settings.json is not a JSON object"))
        else:
            bad_routers = [p for p in CONFLICTING_PLUGINS if enabled.get(p) is True]
            if bad_routers:
                checks.append(
                    make_check(
                        "P-02",
                        "FAIL",
                        f"Conflicting Claude Code routers enabled: {', '.join(bad_routers)}",
                        "Disable conflicting plugins in ~/.claude/settings.json.",
                    )
                )
            else:
                checks.append(make_check("P-02", "PASS", "No conflicting Claude Code routers enabled"))

    ag_mcp, err = load_json_checked(home / ".gemini" / "config" / "mcp_config.json", "CFG-AG-MCP", optional=True)
    if err:
        checks.append(err)
    else:
        checks.append(make_check("CFG-AG-MCP", "PASS", "Antigravity mcp_config.json is valid JSON"))

    _, err = load_json_checked(home / ".gemini" / "config" / "hooks.json", "CFG-AG-HOOKS", optional=True)
    if err:
        checks.append(err)
    else:
        checks.append(make_check("CFG-AG-HOOKS", "PASS", "Antigravity hooks.json is valid JSON"))

    cl_json, err = load_json_checked(home / ".claude.json", "CFG-CLAUDE-JSON", optional=True)
    if err:
        checks.append(err)
    else:
        checks.append(make_check("CFG-CLAUDE-JSON", "PASS", "Claude ~/.claude.json is valid JSON"))

    _, err = load_json_checked(home / ".gentle-ai" / "state.json", "CFG-GENTLE-STATE", optional=True)
    if err:
        checks.append(err)
    else:
        checks.append(make_check("CFG-GENTLE-STATE", "PASS", "Gentle-AI state.json is valid JSON"))

    # 2b. True duplicate MCP server detection & MCP count (P-03 / P-03-STALE)
    disabled_plugins = _disabled_ag_plugins(home)
    ag_servers: dict[str, list[str]] = {}
    ag_top_servers: set[str] = set()
    cl_servers: dict[str, list[str]] = {}
    if isinstance(ag_mcp, dict) and isinstance(ag_mcp.get("mcpServers"), dict):
        for name in ag_mcp["mcpServers"]:
            sname = str(name)
            ag_top_servers.add(sname)
            ag_servers.setdefault(sname, []).append("mcp_config.json")
    stale_hits: list[str] = []
    ag_plugins_dir = home / ".gemini" / "config" / "plugins"
    if ag_plugins_dir.is_dir():
        for pdir in sorted(ag_plugins_dir.iterdir()):
            if not pdir.is_dir():
                continue
            plugin_servers: set[str] = set()
            for fname in ("mcp_config.json", ".mcp.json"):
                mcp_file = pdir / fname
                if not mcp_file.is_file():
                    continue
                try:
                    pdata = json.loads(mcp_file.read_text(encoding="utf-8"))
                    servers = pdata.get("mcpServers", pdata) if isinstance(pdata, dict) else {}
                    if isinstance(servers, dict):
                        for name in servers:
                            plugin_servers.add(str(name))
                except (OSError, json.JSONDecodeError):
                    pass
            if pdir.name in disabled_plugins:
                for sname in sorted(plugin_servers):
                    if sname in ag_top_servers:
                        stale_hits.append(f"disabled-plugin:{pdir.name}({sname})")
            else:
                for sname in sorted(plugin_servers):
                    ag_servers.setdefault(sname, []).append(f"plugin:{pdir.name}")
    ag_mcp_cache = home / ".gemini" / "antigravity" / "mcp"
    for sname in sorted(ag_top_servers):
        if (ag_mcp_cache / f"{sname}_{sname}").is_dir():
            stale_hits.append(f"stale-cache:{sname}_{sname}")
    if isinstance(cl_json, dict) and isinstance(cl_json.get("mcpServers"), dict):
        for name in cl_json["mcpServers"]:
            cl_servers.setdefault(str(name), []).append("~/.claude.json")
    if isinstance(claude_settings, dict) and isinstance(claude_settings.get("mcpServers"), dict):
        for name in claude_settings["mcpServers"]:
            cl_servers.setdefault(str(name), []).append("~/.claude/settings.json")
    dup_mcps = [f"antigravity:{k}({','.join(v)})" for k, v in sorted(ag_servers.items()) if len(v) > 1]
    dup_mcps.extend(f"claude:{k}({','.join(v)})" for k, v in sorted(cl_servers.items()) if len(v) > 1)
    mcp_total = len(ag_servers) + len(cl_servers)
    if dup_mcps:
        checks.append(
            make_check(
                "P-03",
                "WARN",
                f"True duplicate MCP server definition(s): {', '.join(dup_mcps)} (total MCPs={mcp_total})",
                "Keep a single MCP server definition per agent.",
            )
        )
    else:
        checks.append(make_check("P-03", "PASS", f"Zero duplicate MCP definitions (total MCPs={mcp_total})"))
    if stale_hits:
        checks.append(
            make_check(
                "P-03-STALE",
                "WARN",
                f"Stale duplicate plugin/cache MCP entries: {', '.join(stale_hits)}",
                "Uninstall disabled duplicate plugins and remove stale MCP cache directories.",
            )
        )
    else:
        checks.append(make_check("P-03-STALE", "PASS", "Zero stale duplicate plugin/cache MCP entries"))

    # 2c. MCP Allowlist & Version-Pinning check (D-01 / D-01-PIN) — never echoes env values
    allowlist_path = repo_root / "policies" / "mcp-allowlist.json"
    if allowlist_path.is_file():
        try:
            al_data = json.loads(allowlist_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            al_data = {}
        al_agents = al_data.get("agents") if isinstance(al_data, dict) else {}
        known_clis = set(al_data.get("known_local_clis") or []) if isinstance(al_data, dict) else set()

        def _is_pinned(cfg: dict) -> bool:
            if not isinstance(cfg, dict):
                return True
            if "url" in cfg and "command" not in cfg:
                return str(cfg.get("url", "")).startswith("https://")
            cmd = str(cfg.get("command", "")).strip()
            args = [str(a) for a in (cfg.get("args") or []) if isinstance(a, (str, int, float))]
            if not cmd:
                return True
            if cmd in ("npx", "pnpm", "bunx") or cmd.endswith("/npx"):
                return any(re.search(r"(^|[=/])[^@\s]+@\d[\w.\-]*$", a) for a in args)
            if cmd == "uvx" or cmd.endswith("/uvx"):
                return any(re.search(r"==\d[\w.\-]*$", a) for a in args)
            if cmd.startswith("/") or cmd in known_clis:
                return True
            return False

        unlisted: list[str] = []
        unpinned: list[str] = []

        def _check_server_map(agent_key: str, srv_map: object, src_label: str) -> None:
            if not isinstance(srv_map, dict):
                return
            allowed = set(al_agents.get(agent_key) or []) if isinstance(al_agents, dict) else set()
            for sname, scfg in sorted(srv_map.items()):
                if sname not in allowed:
                    unlisted.append(f"{agent_key}:{sname}({src_label})")
                if isinstance(scfg, dict) and not _is_pinned(scfg):
                    unpinned.append(f"{agent_key}:{sname}({src_label})")

        if isinstance(ag_mcp, dict):
            _check_server_map("antigravity", ag_mcp.get("mcpServers"), "mcp_config.json")
        if isinstance(cl_json, dict):
            _check_server_map("claude", cl_json.get("mcpServers"), "~/.claude.json")
            projects = cl_json.get("projects")
            if isinstance(projects, dict):
                for _, pcfg in sorted(projects.items()):
                    if isinstance(pcfg, dict):
                        _check_server_map("claude", pcfg.get("mcpServers"), "claude.projects")

        if unlisted:
            checks.append(
                make_check(
                    "D-01",
                    "WARN",
                    f"Unlisted MCP server(s) not in policies/mcp-allowlist.json: {', '.join(unlisted)}",
                    "Approve in policies/mcp-allowlist.json or remove unverified MCP server.",
                )
            )
        else:
            checks.append(make_check("D-01", "PASS", "All discovered MCP servers are allowlisted"))

        if unpinned:
            checks.append(
                make_check(
                    "D-01-PIN",
                    "WARN",
                    f"Unpinned MCP server launcher(s): {', '.join(unpinned)}",
                    "Pin npx packages with @<version>, uvx with ==<version>, or use absolute/known binary paths.",
                )
            )
        else:
            checks.append(make_check("D-01-PIN", "PASS", "All discovered MCP server launchers are pinned"))

    # 3. Dead symlinks under ~/.gemini/config and ~/.claude/skills
    dead_links: list[str] = []
    for base in (home / ".gemini" / "config", home / ".claude" / "skills"):
        if base.is_dir():
            for root, dirs, files in os.walk(base):
                dirs[:] = [d for d in dirs if d not in ("cache", "marketplaces", "store", "node_modules", ".git")]
                for name in list(dirs) + list(files):
                    p = Path(root) / name
                    if p.is_symlink() and not p.exists():
                        dead_links.append(str(p))
    if dead_links:
        checks.append(
            make_check(
                "SYMLINK-HEALTH",
                "FAIL",
                f"Dead symlink(s) detected: {', '.join(dead_links)}",
                "Remove dead symlinks or run 'ai-workflow sync-links --dry-run'.",
            )
        )
    else:
        checks.append(make_check("SYMLINK-HEALTH", "PASS", "Zero dead symlinks under agent config directories"))

    # 4. Dual-agent skill & MCP footprint check (P-06 / E-03) driven by policies/context-budgets.json
    max_skills_warn = 25
    max_mcps_warn = 5
    cb_path = repo_root / "policies" / "context-budgets.json"
    if cb_path.is_file():
        try:
            cb_data = json.loads(cb_path.read_text(encoding="utf-8"))
            if isinstance(cb_data, dict):
                sw = cb_data.get("max_global_skills_warn")
                mw = cb_data.get("max_global_mcps_warn")
                if isinstance(sw, int) and not isinstance(sw, bool) and sw > 0:
                    max_skills_warn = sw
                if isinstance(mw, int) and not isinstance(mw, bool) and mw > 0:
                    max_mcps_warn = mw
        except Exception:
            pass

    plugin_counts: dict[str, int] = {}
    ag_skill_files: list[Path] = []
    ag_skills_root = home / ".gemini" / "config" / "skills"
    if ag_skills_root.is_dir():
        found = list(ag_skills_root.rglob("SKILL.md"))
        ag_skill_files.extend(found)
        if found:
            plugin_counts["ag:user"] = plugin_counts.get("ag:user", 0) + len(found)
    ag_plugins_root = home / ".gemini" / "config" / "plugins"
    if ag_plugins_root.is_dir():
        for pdir in sorted(ag_plugins_root.iterdir()):
            if not pdir.is_dir() or pdir.name in disabled_plugins:
                continue
            found = list(pdir.rglob("SKILL.md"))
            if found:
                ag_skill_files.extend(found)
                plugin_counts[f"ag:{pdir.name}"] = plugin_counts.get(f"ag:{pdir.name}", 0) + len(found)

    # Claude Code skills: ~/.claude/skills + enabledPlugins under ~/.claude/plugins/cache/ (excluding marketplaces/)
    cl_skill_files: list[Path] = []
    cl_skills_root = home / ".claude" / "skills"
    if cl_skills_root.is_dir():
        found = list(cl_skills_root.rglob("SKILL.md"))
        cl_skill_files.extend(found)
        if found:
            plugin_counts["claude:user"] = plugin_counts.get("claude:user", 0) + len(found)
    enabled_plugins = claude_settings.get("enabledPlugins", {}) if isinstance(claude_settings, dict) else {}
    cl_cache_root = home / ".claude" / "plugins" / "cache"
    if isinstance(enabled_plugins, dict) and cl_cache_root.is_dir():
        for pkey, enabled in sorted(enabled_plugins.items()):
            if not enabled:
                continue
            if "@" in str(pkey):
                pname, mname = str(pkey).split("@", 1)
                candidates = [cl_cache_root / mname / pname, cl_cache_root / pname]
            else:
                pname = str(pkey)
                candidates = [cl_cache_root / pname]
            found_p: list[Path] = []
            for cand in candidates:
                if cand.is_dir():
                    found_p.extend(cand.rglob("SKILL.md"))
                    break
            if found_p:
                cl_skill_files.extend(found_p)
                plugin_counts[f"claude:{pname}"] = plugin_counts.get(f"claude:{pname}", 0) + len(found_p)

    skill_count = len(ag_skill_files) + len(cl_skill_files)

    # Per-agent duplicate-name overlap check (never flags cross-agent parity)
    overlaps: list[str] = []
    for agent_lbl, sfiles in (("ag", ag_skill_files), ("claude", cl_skill_files)):
        seen_names: dict[str, int] = {}
        for sf in sfiles:
            sname = sf.parent.name
            seen_names[sname] = seen_names.get(sname, 0) + 1
        overlaps.extend(f"{agent_lbl}:{k}" for k, cnt in sorted(seen_names.items()) if cnt > 1)

    p_summary = ",".join(f"{k}:{v}" for k, v in sorted(plugin_counts.items())) if plugin_counts else "none"
    disabled_note = f"; disabled_plugins={len(disabled_plugins)}" if disabled_plugins else ""
    if skill_count > max_skills_warn or mcp_total > max_mcps_warn or overlaps:
        parts = []
        if skill_count > max_skills_warn:
            parts.append(f"count={skill_count} (>{max_skills_warn})")
        if mcp_total > max_mcps_warn:
            parts.append(f"mcps={mcp_total} (>{max_mcps_warn})")
        if overlaps:
            parts.append(f"overlaps={','.join(overlaps)}")
        checks.append(
            make_check(
                "P-06",
                "WARN",
                f"Context footprint warning ({'; '.join(parts)}; MCPs={mcp_total}; plugins={p_summary}{disabled_note})",
                "Disable unused plugins/MCPs or tune thresholds in policies/context-budgets.json.",
            )
        )
    else:
        checks.append(
            make_check(
                "P-06",
                "PASS",
                f"Context footprint within thresholds ({skill_count}/{max_skills_warn} skills, 0 overlaps, MCPs={mcp_total}/{max_mcps_warn}; plugins={p_summary}{disabled_note})",
            )
        )

    # 5. Global rules budget & drift check
    verify_script = repo_root / "tests" / "verify_budgets.py"
    if verify_script.is_file():
        env = dict(os.environ, HOME=str(home))
        res = subprocess.run(
            [sys.executable, "-B", str(verify_script)],
            capture_output=True,
            text=True,
            env=env,
        )
        if res.returncode == 0:
            checks.append(make_check("BUDGETS", "PASS", "Global rule budgets and markers verified"))
        else:
            checks.append(
                make_check(
                    "BUDGETS",
                    "FAIL",
                    f"Budget/drift verification failed: {(res.stderr or res.stdout).strip()}",
                    "Run 'ai-workflow sync-links --dry-run' or inspect tests/verify_budgets.py.",
                )
            )

    # 6. Git global config (P-05)
    git_env = dict(os.environ, HOME=str(home))
    branch = subprocess.run(
        ["git", "config", "--global", "--get", "init.defaultBranch"],
        capture_output=True,
        text=True,
        env=git_env,
    )
    excludes = subprocess.run(
        ["git", "config", "--global", "--get", "core.excludesfile"],
        capture_output=True,
        text=True,
        env=git_env,
    )
    if branch.returncode == 0 and excludes.returncode == 0:
        checks.append(make_check("P-05", "PASS", "Git global init.defaultBranch and core.excludesfile configured"))
    else:
        checks.append(
            make_check(
                "P-05",
                "WARN",
                "Git global init.defaultBranch or core.excludesfile missing",
                "Configure git config --global init.defaultBranch main && core.excludesfile ~/.config/git/ignore",
            )
        )

    # 7. Retired codegraph remnant detection (S24.5a)
    try:
        cg_remnants = codebase_memory_migrate.collect_codegraph_remnants(home, repo_root)
    except Exception as exc:
        checks.append(
            make_check(
                "CODEGRAPH-RETIRED",
                "WARN",
                f"Unable to inspect retired codegraph remnants: {exc}",
                "Run 'ai-workflow migrate-codebase-memory --dry-run' to inspect remnants.",
            )
        )
    else:
        if cg_remnants:
            checks.append(
                make_check(
                    "CODEGRAPH-RETIRED",
                    "WARN",
                    f"Retired codegraph remnant(s) detected: {'; '.join(cg_remnants)}",
                    "Run 'ai-workflow migrate-codebase-memory --dry-run' to review cleanup.",
                )
            )
        else:
            checks.append(
                make_check(
                    "CODEGRAPH-RETIRED",
                    "PASS",
                    "Zero retired codegraph remnants detected",
                )
            )

    # 8. codebase-memory health check (S24.5a)
    try:
        cbm_status, cbm_msg, cbm_fix = codebase_memory_migrate.check_cbm_health(home)
    except Exception as exc:
        checks.append(
            make_check(
                "CBM-HEALTH",
                "WARN",
                f"Unable to inspect codebase-memory health: {exc}",
                codebase_memory_migrate.CBM_REMEDIATION,
            )
        )
    else:
        checks.append(make_check("CBM-HEALTH", cbm_status, cbm_msg, cbm_fix))

    # 9. Third-party tool versions and path ownership (S27.5)
    checks.append(check_tool_versions(repo_root))
    checks.append(check_ownership(home, repo_root))

    return checks


def run_project_checks(project_dir: Path) -> list[dict[str, str]]:
    checks: list[dict[str, str]] = []
    agents_md = project_dir / "AGENTS.md"
    if not agents_md.is_file():
        checks.append(
            make_check(
                "PROJ-AGENTS",
                "FAIL",
                f"Missing AGENTS.md in {project_dir}",
                "Run 'project-bootstrap' or 'ai-workflow init' in this repository.",
            )
        )
    else:
        txt = agents_md.read_text(encoding="utf-8", errors="ignore")
        if "## Commands" in txt and "## High-Risk Surfaces" in txt:
            checks.append(make_check("PROJ-AGENTS", "PASS", "AGENTS.md contains ## Commands and ## High-Risk Surfaces"))
        else:
            checks.append(
                make_check(
                    "PROJ-AGENTS",
                    "FAIL",
                    "AGENTS.md missing ## Commands or ## High-Risk Surfaces",
                    "Add required sections from ~/.config/ai-workflow/templates/AGENTS.md.",
                )
            )
        missing_verbs = [v for v in REQUIRED_VERBS if not re.search(rf"(^|[^a-zA-Z0-9_-]){re.escape(v)}([^a-zA-Z0-9_-]|$)", txt)]
        if missing_verbs:
            checks.append(
                make_check(
                    "PROJ-CONTRACT",
                    "WARN",
                    f"AGENTS.md missing Command Contract verbs: {', '.join(missing_verbs)}",
                    "Adopt the 10-verb Command Contract in AGENTS.md / justfile / Makefile.",
                )
            )
        else:
            checks.append(make_check("PROJ-CONTRACT", "PASS", "All 10 Command Contract verbs declared in AGENTS.md"))

    def _read_regular_bounded(path: Path, max_bytes: int = 65536) -> str | None:
        if path.is_symlink() or not path.is_file():
            return None
        try:
            with path.open("rb") as fh:
                return fh.read(max_bytes).decode("utf-8", errors="ignore")
        except OSError:
            return None

    def _select_task_runner(pdir: Path) -> tuple[str, str] | None:
        manifest_txt = _read_regular_bounded(pdir / ".ai-workflow.yml")
        preferred: str | None = None
        if manifest_txt is not None:
            m_tr = re.search(r"(?m)^task_runner:\s*['\"]?(just|make)['\"]?\s*$", manifest_txt)
            if m_tr:
                preferred = m_tr.group(1)
        just_ok = not (pdir / "justfile").is_symlink() and (pdir / "justfile").is_file()
        make_ok = not (pdir / "Makefile").is_symlink() and (pdir / "Makefile").is_file()
        if preferred == "make" and make_ok:
            return ("make", "Makefile")
        if preferred == "just" and just_ok:
            return ("just", "justfile")
        if just_ok:
            return ("just", "justfile")
        if make_ok:
            return ("make", "Makefile")
        return None

    active_runner = _select_task_runner(project_dir)
    if active_runner is not None:
        runner_bin, runner_file = active_runner
        if shutil.which(runner_bin):
            checks.append(make_check("PROJ-RUNNER", "PASS", f"Task runner '{runner_bin}' is installed"))
        else:
            fix_hint = (
                "Install 'just' or bootstrap with --task-runner make"
                if runner_bin == "just"
                else "Install 'make'"
            )
            checks.append(
                make_check(
                    "PROJ-RUNNER",
                    "WARN",
                    f"Task runner '{runner_bin}' is not installed in PATH",
                    fix_hint,
                )
            )
        runner_txt = _read_regular_bounded(project_dir / runner_file)
        if runner_txt is not None:
            found_stubs = set(re.findall(r"TODO:\s*configure\s+'([a-z0-9-]+)'", runner_txt))
            stub_verbs = [v for v in REQUIRED_VERBS if v in found_stubs]
            if not stub_verbs:
                checks.append(
                    make_check(
                        "PROJ-STUBS",
                        "PASS",
                        f"All 10 Command Contract verbs in {runner_file} are wired (0 TODO stubs)",
                    )
                )
            else:
                checks.append(
                    make_check(
                        "PROJ-STUBS",
                        "WARN",
                        f"{len(stub_verbs)}/10 Command Contract verbs in {runner_file} are still TODO stubs: {', '.join(stub_verbs)}",
                        f"Replace TODO stubs in {runner_file} with real project commands",
                    )
                )

    if (project_dir / "GLOSSARY.md").is_file():
        checks.append(make_check("PROJ-GLOSSARY", "PASS", "GLOSSARY.md present"))
    else:
        checks.append(make_check("PROJ-GLOSSARY", "WARN", "GLOSSARY.md missing", "Copy templates/GLOSSARY.md"))

    gitignore = project_dir / ".gitignore"
    if gitignore.is_file():
        gi_txt = gitignore.read_text(encoding="utf-8", errors="ignore")
        missing_gi = [pat for pat in (".env", "*.pem", "*.key") if pat not in gi_txt]
        if not missing_gi:
            checks.append(make_check("PROJ-GITIGNORE", "PASS", ".gitignore protects .env, *.pem, and *.key files"))
        else:
            checks.append(
                make_check(
                    "PROJ-GITIGNORE",
                    "WARN",
                    f".gitignore missing secret patterns: {', '.join(missing_gi)}",
                    "Add .env*, *.pem, *.key to .gitignore",
                )
            )
    else:
        checks.append(make_check("PROJ-GITIGNORE", "WARN", ".gitignore missing", "Add .gitignore with .env*, *.pem, *.key"))

    specs_dir = project_dir / "specs"
    if specs_dir.is_dir():
        invalid_specs: list[str] = []
        active_specs: list[str] = []
        for sf in sorted(specs_dir.glob("*/spec.md")):
            if sf.parent.name == "_template":
                continue
            stxt = sf.read_text(encoding="utf-8", errors="ignore")
            m = re.search(r"\*\*Status:\*\*\s*`?([A-Za-z]+)`?", stxt)
            if not m:
                invalid_specs.append(sf.parent.name)
            else:
                active_specs.append(f"{sf.parent.name}={m.group(1)}")
        if invalid_specs:
            checks.append(
                make_check(
                    "PROJ-SPECS",
                    "WARN",
                    f"Spec(s) missing Status header: {', '.join(invalid_specs)}",
                    "Add '- **Status:** `Draft`' or `Approved` to each specs/*/spec.md.",
                )
            )
        else:
            summary_txt = ", ".join(active_specs) if active_specs else "none"
            checks.append(make_check("PROJ-SPECS", "PASS", f"specs/ valid (active: {summary_txt})"))
    elif (project_dir / ".ai-workflow.yml").is_file():
        checks.append(
            make_check(
                "PROJ-SPECS",
                "PASS",
                "Initialized via .ai-workflow.yml; specs/ created on demand via 'ai-workflow new-spec'",
            )
        )
    else:
        checks.append(make_check("PROJ-SPECS", "WARN", "specs/ directory missing", "Run 'ai-workflow init' or create specs/."))

    return checks


def main(argv: list[str]) -> int:
    as_json = False
    mode = ""
    project_path = Path.cwd()

    i = 0
    while i < len(argv):
        arg = argv[i]
        if arg == "--json":
            as_json = True
        elif arg == "--global":
            mode = "global"
        elif arg == "--project":
            mode = "project"
            if i + 1 < len(argv) and not argv[i + 1].startswith("-"):
                project_path = Path(argv[i + 1]).resolve()
                i += 1
        else:
            print(f"Usage error: unknown option '{arg}'", file=sys.stderr)
            return 2
        i += 1

    if not mode:
        print("Usage: ai-workflow doctor (--global | --project [path]) [--json]", file=sys.stderr)
        return 2

    home = Path(os.environ.get("HOME", str(Path.home())))
    repo_root = Path(os.environ.get("AI_WORKFLOW_ROOT", str(REPO_ROOT)))

    checks = run_global_checks(home, repo_root) if mode == "global" else run_project_checks(project_path)
    summary = {
        "pass": sum(1 for c in checks if c["status"] == "PASS"),
        "warn": sum(1 for c in checks if c["status"] == "WARN"),
        "fail": sum(1 for c in checks if c["status"] == "FAIL"),
    }

    if as_json:
        print(json.dumps({"scope": mode, "summary": summary, "checks": checks}, indent=2))
    else:
        print(f"AI-Workflow Doctor ({mode}): {summary['pass']} pass, {summary['warn']} warn, {summary['fail']} fail")
        for c in checks:
            print(f"  [{c['status']}] {c['id']}: {c['message']}")
            if "remediation" in c:
                print(f"         Fix: {c['remediation']}")

    if summary["fail"] > 0:
        return 1
    if summary["warn"] > 0:
        return 3
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
