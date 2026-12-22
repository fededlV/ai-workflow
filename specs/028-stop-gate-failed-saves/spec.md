# Specification: `028-stop-gate-failed-saves`

- **Change ID:** `028-stop-gate-failed-saves`
- **Tier:** `Tier 3` (Touches High-Risk Surface: `bin/lib/review_gate.py`, the dual-agent `Stop` review gate)
- **Surfaces:** `bin/lib/review_gate.py`, `tests/test_review_gate.sh`, `CHANGELOG.md`
- **Product Brief:** Spec 025 Gentle-AI RDD review (lineage `review-e0d78f84342a9ce4`), advisory findings `R3-gate-counts-failed-save` (reliability) and `R4-gate-counts-failed-adapter` (resilience)
- **Status:** `Approved`
- **Approved By:** `Federico de la Vega`
- **Approval Date:** `2026-12-22`
- **Review Gate:** `auto`
- **Baseline Commit:** `d49498d5142a0f29979fbde3acf4406fc6aeb084`
- **Created:** `2026-12-20`

---

## 1. Objective

`review_gate.unsaved_commit()` decides whether the `Stop` gate reminds the agent to save knowledge after commits. It treats any Engram save **attempt** as a save: the moment it sees a `tool_use` for `mem_save`, `mem_session_summary`, `engram save`, or `ai-workflow memory save`, it clears the pending state, without looking at the result.

A failed save therefore silences the reminder. Concretely, in Claude Code auto mode `mem_save` is refused (its `tool_result` has `is_error: true`), and a failed `ai-workflow memory save` exits non-zero (its Bash `tool_result` has `is_error: true`); both currently count as saved, so the session ends with commits and nothing in Engram. In this repository's own transcripts, the gate was silent at 20 of 251 turn ends that had unsaved commits (measurement in `handoff.md`).

**Outcome:** a save counts only when its matching `tool_result` reports success, the same rule the gate already applies to `git commit`. The gate reminds when the last successful commit was issued after the last successful save.

---

## 2. Assumptions & Preconditions

- `A1` **(Transcript shape):** Claude Code writes each `tool_use` block (`id`, `name`, `input`) in an assistant message and the matching `tool_result` block (`tool_use_id`, `is_error`) in a later user message. The gate already relies on this pairing for commits (`pending` keyed by `tool_use` id). A refused or denied tool call, and a Bash command that exits non-zero, produce a `tool_result` with `is_error: true`. Success is any other result: `is_error` is `false` or absent.
- `A2` **(Self-protection):** `bin/lib/review_gate.py` is in `hooks/pre-tool-guard.py` `PROTECTED_PATHS`; as in Spec 025 `A6`, the agent writes tests and a scratch edit script, and the human applies and commits the code change.
- `A3` **(Known limits):** a compound Bash command whose final status masks the save's failure (`ai-workflow memory save … ; echo done`) still reports success; the gate cannot see inside one command. A command moved to the background gets a first `tool_result` without `is_error` before it finishes, so it counts as successful, for commits and saves alike. Both are out of scope.
- `A4` **(Replayed records):** transcripts also hold `api-request-blob` lines that repeat earlier `tool_use` and `tool_result` blocks with the same ids, sometimes the `tool_use` without its result yet. Only the first `tool_use` and the first `tool_result` of an id describe what happened. No wrong reminder caused by a replay was observed; `S28.1g` prevents it.

---

## 3. Acceptance Criteria (Deterministic & Falsifiable)

### `S28.1`: Only successful saves count
- **`S28.1a`:**
  - **Given:** a transcript where a successful `git commit` is followed by a save `tool_use` (`mcp__engram__mem_save`, `mcp__plugin_engram_engram__mem_session_summary`, Bash `engram save …`, or Bash `ai-workflow memory save …`) whose `tool_result` has `is_error: true`.
  - **When:** the `Stop` gate evaluates the session.
  - **Then:** `unsaved_commit()` returns `True` and the gate emits the memory reminder (one case per save kind in `tests/test_review_gate.sh`).
- **`S28.1b`:**
  - **Given:** the same transcripts with `is_error: false` on the save's `tool_result`.
  - **When:** the gate evaluates the session.
  - **Then:** it stays silent (existing `S21.9` and `S25.3a` cases keep passing unchanged).
- **`S28.1c`:**
  - **Given:** a commit followed by a save `tool_use` that has no matching `tool_result` in the transcript.
  - **When:** the gate evaluates the session.
  - **Then:** the save does not count: `unsaved_commit()` returns `True`.
- **`S28.1d`:**
  - **Given:** a failed save followed by a successful save, both after the commit.
  - **When:** the gate evaluates the session.
  - **Then:** it stays silent.
- **`S28.1e`:**
  - **Given:** a commit followed by a save whose `tool_result` has no `is_error` key.
  - **When:** the gate evaluates the session.
  - **Then:** it stays silent.
- **`S28.1f`:**
  - **Given:** a commit and a save whose `tool_use` blocks both come before either `tool_result`, and both results report success.
  - **When:** the gate evaluates the session, with the two results in either order.
  - **Then:** the order of the `tool_use` blocks decides: commit then save stays silent; save then commit makes `unsaved_commit()` return `True`.
- **`S28.1g`:**
  - **Given:** a successful commit and a later successful save, followed by `api-request-blob` lines that repeat the commit's `tool_use` and `tool_result` and the save's `tool_use` without its result.
  - **When:** the gate evaluates the session.
  - **Then:** it stays silent. With a failed save instead, the same replay makes `unsaved_commit()` return `True`.
- **`S28.1h`:**
  - **Given:** a successful commit, then a save `tool_use` whose `id` is missing, empty, or not a string, and a non-error `tool_result` whose `tool_use_id` has the same invalid value.
  - **When:** the gate evaluates the session.
  - **Then:** the save does not count: `unsaved_commit()` returns `True`, without an exception.

### `S28.2`: Existing behavior unchanged
- **`S28.2a`:**
  - **Given:** the full `tests/test_review_gate.sh` suite.
  - **When:** it runs after the change.
  - **Then:** every pre-existing case passes unchanged, including "a save before the last commit does not count", the once-per-session marker, and the closure-save path.

---

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | Still one linear pass over the transcript; memory grows only with the number of commit and save calls. |
| **Security** | No new inputs or outputs; reminder text unchanged. |
| **Accessibility** | N/A: hook logic only. |
| **Privacy/PII** | N/A: no new data read or stored. |
| **Availability** | The reminder still fires at most once per session (existing marker), so a failed save cannot cause a loop. |
| **Cost** | Zero. |
| **Compatibility** | Unknown transcript lines are still ignored. |

---

## 5. Risks, Edge Cases & Failure Modes

- **R1 — More reminders:** sessions whose only save attempt failed now get one reminder; this is the intended behavior and the reminder already says to tell the user and stop when saving is blocked.
- **R2 — Masked failures and background commands:** see `A3`.
- **R3 — Replayed records:** see `A4` and `S28.1g`.
- **Rollback:** `git revert -m 1` of the merge commit, so that code, tests and changelog go back together.

---

## 6. Boundaries & Out of Scope

- **In Scope:** `S28.1`–`S28.2`.
- **Out of Scope:** the reminder text, `GIT_COMMIT_RE` / `ENGRAM_SAVE_RE` patterns, the other Spec 025 advisory findings, and Antigravity transcript formats.
