# Implementation Tasks: `<change-slug>`

- **Spec Reference:** `specs/<change-slug>/spec.md` (`Status` must be `Approved` before execution)
- **Delivery Strategy:** Bottom-up TDD (`Red -> Green -> Refactor`), reviewable vertical slices (`<= 400` authored changed lines per commit).

---

## Task Breakdown

### `T1`: `<Task Title>`
- **Covers Spec IDs:** `S1.1`
- **Dependencies:** `None`
- **Route:** `worker | parallel-worktree | inline (Tier 1 only) | human-only`
- **Risk Tier:** `medium | high (name High-Risk Surface)`
- **Skills:** `<skill>` <!-- Optional: skills that the builder loads first, separated by commas. Delete the line if none. -->
- **Target Modules / Files:**
  - `<path/to/file>`
- **Acceptance Criteria:**
  - [ ] RED test written and observed failing.
  - [ ] Minimal implementation passes tests GREEN.
  - [ ] Verification command passes and (if high risk) independent verifier completes cleanly.
- **Verification Command:** `<exact command>`
- **Status:** `[ ] pending`
