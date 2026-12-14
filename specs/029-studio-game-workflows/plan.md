# Implementation plan for Studio game workflows

[Approved specification](spec.md) · 2026-12-14 · Improvement

## Summary

Extend the shared resource set with eight short, searchable entries. Keep detailed guidance inside each entry. Route on intent from both game-building workflows and keep the existing creation flow for a whole game.

## Technical context and project structure

- Under `Editor/Sources/AdaEditor/Assets/AgentSkills/` own `SKILL.md` in ada-prototype, ada-game-systems, ada-level-design, ada-narrative, ada-balance, ada-playtest, ada-game-qa, ada-game-polish, ada-game-builder and ada-autonomous-studio, plus the shared `NOTICE.md`.
- Test real exported content with `Editor/WebUI/test/agent-workspace.test.mjs`. Native Swift store and WebUI dispatch already handle these resources.
- Own `Editor/Documentation/AgentGameWorkflows.md`, `Editor/Documentation/AgentCatalog.md`, `Editor/Documentation/AgentGuides/agent-tools.md`, `Editor/scripts/update-offline-documentation.py` and the regenerated entries in `Editor/Sources/AdaEditor/Assets/Documentation/catalog.json`. Preserve pre-existing catalog edits.
- Design artifacts live here. See [research](research.md), [record types](data-model.md), [catalog contract](contracts/catalog.md) and [examples](quickstart.md).

## Constitution check

The user approved revision 07c17c0b. The work preserves project scope and permissions. No new tool, editor UI, storage or runtime behavior is needed. The design review found no exception to the contributor workflow.

## AdaEngine validation

Use the runner for Red, Green and Refactor with `node --test --test-name-pattern=game.workflows Editor/WebUI/test/agent-workspace.test.mjs`. Verify production search, individual reads, both routing entries, attribution and access to the offline article. Exercise the native store, existing genre and greeting tests, and all three examples separately. Compare the browser host restriction with native instructions. Run the offline generator and its check, WebUI tests, lint, analysis/build, localization and applicable Python and content checks. Document unavailable live hosts. Use Spec Kit convergence, independent Ada review and the final verification gate.
