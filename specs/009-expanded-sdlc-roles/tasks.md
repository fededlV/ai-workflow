# Tasks: `009-expanded-sdlc-roles`

- **Spec:** `specs/009-expanded-sdlc-roles/spec.md` (`Status: Approved`)
- **Tier:** `Tier 3` (Requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`prompts/product/brief.md` + `prompts/ux/a11y-audit.md` + enrich `templates-optional/entry-modes/greenfield/docs/product-brief.md` + `Product Brief:` in `templates/specs/_template/spec.md` + WCAG 2.2 AA/`axe-core` in `sdlc-qa-and-browser/SKILL.md`) — *depends on `specs/001`, `specs/004`*
  - **Commit:** `feat(roles): add Product brief and UX/WCAG 2.2 AA prompts and templates`
  - **Verify:** `python3 tests/validate_schemas.py && bash tests/test_t4_skills.sh`
  - **Risk:** `Risk: none`

- **T2a** (`policies/role-permissions.json` + `--policies` validator in `tests/validate_schemas.py` + policy-driven fail-closed `plan`/`edit` lookup, immutable `reviewer`/`architect` floor, and policy-driven handoff ledger classification in `bin/ai-delegate` + `tests/test_agent_security.sh` `S9.1`/`S9.2`) — *depends on T1, `specs/003`*
  - **Commit:** `feat(security): enforce fail-closed role-permission matrix in ai-delegate`
  - **Verify:** `python3 tests/validate_schemas.py --policies && bash tests/test_t2_ai_delegate.sh && bash tests/test_agent_security.sh`
  - **Risk:** `Risk: security (must enforce immutable reviewer/architect plan floor and fail-closed fallback)`

- **T2b** (`--untrusted-file` `<untrusted_data>` delimiter + case-insensitive `UNTRUSTED_DELIMITER_INJECTION` / `UNTRUSTED_FILE_ERROR` exit `2` + `source` sanitization in `bin/ai-delegate` + exact isolation rule in `sdlc-qa-and-browser` & `sdlc-security-and-adversarial-review` + `S9.4` in `tests/test_agent_security.sh`) — *depends on T2a*
  - **Commit:** `feat(security): add untrusted_data delimiter guard and prompt-injection isolation rules`
  - **Verify:** `python3 tests/validate_schemas.py && bash tests/test_agent_security.sh`
  - **Risk:** `Risk: security (must reject closing delimiter injection and sanitize source attribute)`

- **T3** (`policies/mcp-allowlist.json` + `doctor --global` `D-01`/`D-01-PIN` checks with zero `env` echo + `GLOSSARY.md` + register `policies/**` in `AGENTS.md` + `S9.3` in `tests/test_agent_security.sh` & register in `tests/run_all.sh`) — *depends on T2a, `specs/002`*
  - **Commit:** `feat(security): add per-agent MCP allowlist policy and doctor verification`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: security (must flag unlisted/unpinned MCP servers strictly read-only)`
