# Tasks: `016-ai-app-and-mobile-packs`

- **Spec:** `specs/016-ai-app-and-mobile-packs/spec.md` (`Status: Approved`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `bin/ai-workflow`, plus `bin/lib/detect_packs.py`, `bin/lib/add_module.py`)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1a** (`packs/ai-app/files/docs/{ai-app-checklist,ai-owasp-llm-threat-model,ai-observability-finops,ai-streaming-error-patterns}.md`, `packs/ai-app/skills/pack-ai-app/SKILL.md` [`<= 40` lines])
  - **Commit:** `feat(packs): add ai-app domain guides, checklist, and pack skill`
  - **Verify:** `python3 -B -c "import pathlib, tests.validate_schemas as vs; caps={'packs/ai-app/files/docs/ai-app-checklist.md':30,'packs/ai-app/skills/pack-ai-app/SKILL.md':40}; files=list(pathlib.Path('packs/ai-app/files/docs').glob('*.md'))+[pathlib.Path('packs/ai-app/skills/pack-ai-app/SKILL.md')]; [(_ for _ in ()).throw(AssertionError(f'{p}:{len(p.read_text().splitlines())}>{caps.get(str(p),55)}')) for p in files if len(p.read_text().splitlines())>caps.get(str(p),55)]; m,_=vs.split_frontmatter(pathlib.Path('packs/ai-app/skills/pack-ai-app/SKILL.md').read_text()); assert m.get('name')=='pack-ai-app'; print('OK')"`
  - **Risk:** `Risk: none`

- **T1b** (`packs/ai-app/files/evals/product/{golden-dataset.jsonl,eval-config.json}`, `packs/ai-app/pack.json`, initial `S16.1` tests in `tests/test_ai_app_mobile_packs.sh`) — *depends on T1a*
  - **Commit:** `feat(packs): add ai-app product eval starters, manifest exports, and S16.1 tests`
  - **Verify:** `bash tests/test_ai_app_mobile_packs.sh && python3 -B tests/validate_schemas.py --packs`
  - **Risk:** `Risk: none`

- **T2a** (`packs/mobile/files/docs/{mobile-quality-checklist,mobile-security-permissions,mobile-deep-links,mobile-testing-release}.md`, `packs/mobile/skills/pack-mobile-rn/SKILL.md` [`<= 40` lines]) — *independent of T1a/T1b*
  - **Commit:** `feat(packs): add mobile React Native/Expo guides, checklist, and pack skill`
  - **Verify:** `python3 -B -c "import pathlib, tests.validate_schemas as vs; caps={'packs/mobile/files/docs/mobile-quality-checklist.md':30,'packs/mobile/skills/pack-mobile-rn/SKILL.md':40}; files=list(pathlib.Path('packs/mobile/files/docs').glob('*.md'))+[pathlib.Path('packs/mobile/skills/pack-mobile-rn/SKILL.md')]; [(_ for _ in ()).throw(AssertionError(f'{p}:{len(p.read_text().splitlines())}>{caps.get(str(p),55)}')) for p in files if len(p.read_text().splitlines())>caps.get(str(p),55)]; m,_=vs.split_frontmatter(pathlib.Path('packs/mobile/skills/pack-mobile-rn/SKILL.md').read_text()); assert m.get('name')=='pack-mobile-rn'; print('OK')"`
  - **Risk:** `Risk: none`

- **T2b** (`packs/mobile/files/eas.json.example`, `packs/mobile/files/e2e/maestro/smoke.yaml`, `packs/mobile/pack.json`, `S16.2` tests in `tests/test_ai_app_mobile_packs.sh`) — *depends on T1b (shared test file), T2a*
  - **Commit:** `feat(packs): add mobile EAS/Maestro starters, manifest exports, and S16.2 tests`
  - **Verify:** `bash tests/test_ai_app_mobile_packs.sh && python3 -B tests/validate_schemas.py --packs`
  - **Risk:** `Risk: none`

- **T3** (`bin/lib/detect_packs.py`, `bin/lib/add_module.py`, `bin/ai-workflow` help, `S16.3`–`S16.5` tests in `tests/test_ai_app_mobile_packs.sh`, register in `tests/run_all.sh`, update `CHANGELOG.md`) — *depends on T1b, T2b*
  - **Commit:** `feat(cli): wire standard-profile checklists and opt-in ai-app/mobile modules in ai-workflow add`
  - **Verify:** `bash tests/run_all.sh && python3 -B tests/verify_budgets.py && git diff --quiet fda1b6d..HEAD -- GLOBAL_RULES.md rules/ plugins/sdlc-studio/skills/`
  - **Risk:** `Risk: security (file-copying CLI with nested symlink/path-escape boundary)`
