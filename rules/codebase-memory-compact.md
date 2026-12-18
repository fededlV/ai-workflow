# Codebase Memory MCP Protocol

Use `codebase-memory` MCP for structural code discovery in indexed repositories.

## 1. Graph-First Discovery
- Check `list_projects` or `index_status` first; if indexed, query the graph before broad `grep`/`glob` scans.
- Prefer `get_architecture` (overview), `search_graph` (symbol/concept lookup), `get_code_snippet` (exact bodies), `trace_path` (callers/callees/risk), `query_graph` (bounded Cypher), and `detect_changes` (git diff blast radius).
- If a repository is unindexed or the MCP is unavailable, fall back cleanly to standard file search without blocking.

## 2. Worktree & Root Discipline
- Global `ignore_worktrees = true` skips auto-indexing sibling worktrees.
- Run explicit `index_repository` only on real git repository roots (or a specific worktree when blast-radius analysis is needed, removing it afterward via `delete_project`).
- Never index `$HOME`, `/tmp`, or parent workspace directories, and never copy or share SQLite graph DBs across worktrees.

## 3. Canonical ADR Boundary
- Never call `manage_adr`; `docs/adr/` and Engram (`mem_save`) remain the sole canonical stores for architectural decisions.
