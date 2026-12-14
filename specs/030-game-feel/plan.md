# Player feedback in Studio

[Approved design](spec.md) · 2026-12-14 · Improvement

## Summary

Keep one timing diagnosis in ada-game-feel. Integrate the related design checks into existing authoring skills. Preserve all tooling, project and genre boundaries.

## Technical context and project structure

Own SKILL.md under Editor/Sources/AdaEditor/Assets/AgentSkills/ for ada-game-feel, ada-game-builder, ada-autonomous-studio, ada-game-systems, ada-prototype, ada-level-design, ada-balance, ada-playtest, ada-game-qa, ada-game-polish, ada-game-ui, ada-3d-animation and ada-sound-design. The catalog reads one entry at a time. Preserve its source and APIs. See [research](research.md) and [catalog](contracts/catalog.md).

Extend Editor/WebUI/test/agent-workspace.test.mjs through actual resource export and tool calls. Keep the eight existing attribution checks. Update Editor/Documentation/AgentGameWorkflows.md with the [examples](quickstart.md), AgentCatalog.md for navigation and AgentGuides/agent-tools.md for contributors. Regenerate Editor/Sources/AdaEditor/Assets/Documentation/catalog.json. Preserve the previous local workflow additions.

## Constitution check

Revision 6564820c is approved. This change only extends agent instructions, tests and guides. It adds no UI, storage or runtime permission. The [observation model](data-model.md) fits existing notes. No governance exception required.

## AdaEngine validation

Use node --test --test-reporter=tap --test-name-pattern=game.workflows Editor/WebUI/test/agent-workspace.test.mjs for Red, Green and Refactor. Verify browser and native topic reads, route and attribution, native greeting size, current examples, reduced-motion and silent variants. Run the offline check and contribution profile with browser tool dispatch smoke. Keep scenario responses, native resource checks and unverified live Play distinct. Complete convergence and independent review before Done.
