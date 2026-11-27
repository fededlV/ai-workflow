# Tasks: `009-expanded-sdlc-roles`

- **Spec:** `specs/009-expanded-sdlc-roles/spec.md` (`Status: Draft`)
- **Tier:** `Tier 3` (Requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`prompts/product/brief.md` + `templates/docs/product-brief.md` + `prompts/qa/ux-a11y-audit.md` + WCAG 2.2 AA / `axe-core` update in `sdlc-qa-and-browser`) — *depends on `specs/001`*
  - **Commit:** `feat(roles): add Product brief and UX/WCAG 2.2 AA accessibility prompts and templates`
  - **Verify:** `python3 tests/validate_schemas.py && bash tests/test_t4_skills.sh`
  - **Risk:** `Risk: none`

- **T2** (`policies/role-permissions.json` + policy-driven `plan`/`edit` enforcement in `bin/ai-delegate` + prompt-injection isolation rules) — *depends on T1, `specs/003`*
  - **Commit:** `feat(security): enforce role-permission matrix and prompt-injection isolation in ai-delegate`
  - **Verify:** `bash tests/test_t2_ai_delegate.sh && bash tests/test_agent_security.sh`
  - **Risk:** `Risk: security (default-to-plan fallback for all non-builder roles)`

- **T3** (`policies/mcp-allowlist.json` + `doctor --global` MCP allowlist check + full suite) — *depends on T2, `specs/002`*
  - **Commit:** `feat(security): add MCP allowlist policy and doctor verification`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: security (must flag unlisted MCP servers without mutating configs)`
