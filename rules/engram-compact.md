# Engram Persistent Memory Protocol

Engram (`engram` MCP) is always active across sessions and compactions.

## 1. Session Start
- Before any project-scoped memory read (`mem_context`, `mem_search`, `mem_review`), call `mem_current_project` passing the workspace `cwd` (when supported) and wait for its result.
- Use the exact returned `project` key for all project-scoped reads; if unresolved or ambiguous, never guess or fall back to an all-projects search unless the user explicitly asks for cross-project recall.
- Never invent a session ID or call `mem_session_start`; omit `session_id` if none is supplied by the runtime.

## 2. Proactive Save (`mem_save`)
- Save without waiting to be asked after: architectural/design decisions, bug fixes (with root cause), workflow/config changes, non-obvious discoveries, conventions, or learned user preferences.
- Structure `content` concisely as `What / Why / Where / Learned`. Reuse a stable `topic_key` to upsert evolving topics.

## 3. Proactive Search & Lifecycle
- Search (`mem_context` -> `mem_search` -> `mem_get_observation`) when the user references past work or before starting unfamiliar project tasks.
- Treat `needs_review` memories as stale context and verify against current evidence before relying on them; never auto-call `mark_reviewed`.

## 4. Session Close & Compaction
- Before ending a session or immediately after compaction, call `mem_session_summary` with: `Goal`, `Instructions`, `Discoveries`, `Accomplished`, `Next Steps`, and `Relevant Files`.

## 5. Delivery Guarantee
- Memory calls are internal bookkeeping and NEVER replace replying to the user. Save memory before composing your final message, and always deliver the complete answer even if a memory call fails.
