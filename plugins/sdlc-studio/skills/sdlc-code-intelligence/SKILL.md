---
name: sdlc-code-intelligence
description: Structural code discovery, call-graph tracing, complexity hot-path queries, and diff blast-radius analysis via codebase-memory MCP.
---

# SDLC Code Intelligence

Use `codebase-memory` MCP for graph-first code exploration, impact analysis, and complexity auditing in indexed repositories.

## 1. Orientation & Symbol Discovery

1. Confirm index state with `list_projects` or `index_status`; fall back cleanly to file search if unindexed.
2. Map subsystem boundaries and Leiden clusters with `get_architecture` before reading raw files.
3. Locate symbols via `search_graph`:
   - Use `query` (BM25 full-text), `name_pattern` (regex), or `semantic_query` (string-array of domain terms).
   - Paginate large result sets with `has_more` and `offset` rather than widening scans.
4. Read exact symbol implementations with `get_code_snippet` instead of loading whole files.

## 2. Tracing, Hot-Path Cypher & Blast Radius

- **Call & Data Paths (`trace_path`):** Trace `calls`, `data_flow`, and `cross_service` edges and inspect `risk_labels` on affected boundaries.
- **Complexity Hot-Paths (`query_graph`):** Always bound Cypher queries with `LIMIT` when inspecting `complexity`, `cognitive`, `loop_depth`, `transitive_loop_depth`, or `recursive` properties.
- **Diff Blast Radius (`detect_changes`):** Pass `since` (commit or ref) to map modified symbols to impacted callers before editing or reviewing.

## 3. Indexing Discipline & Boundaries

- Global `ignore_worktrees = true` prevents automatic sibling worktree indexing.
- Run explicit `index_repository` (`mode="fast"`) only on real git roots—or on a specific worktree when blast-radius analysis is needed, cleaning up via `delete_project` when the worktree is removed.
- Never index `$HOME`, `/tmp`, or parent directories, and never copy graph DBs across worktrees.
- **Strict `manage_adr` Ban:** Never call `manage_adr`; keep architectural decisions exclusively in `docs/adr/` and Engram.
