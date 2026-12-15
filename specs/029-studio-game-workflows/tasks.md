# Studio game workflow tasks

## Setup and shared behavior

- [x] T001 Confirm approval, resource scope and existing editor package boundaries in plan.md.
- [x] T002 Record Red for topic discovery, read and routing through Editor/WebUI/test/agent-workspace.test.mjs using the shared export.

## Game authoring

All skill paths below are SKILL.md under Editor/Sources/AdaEditor/Assets/AgentSkills/ on all hosts. Each story depends on T002.

- [x] T003 [US1] Write ada-prototype and distinguish design, quick trial and slice in the fishing scenario.
- [x] T004 [US2] Write ada-game-systems, ada-level-design and ada-narrative and trace ferry state.
- [x] T005 [US3] Write ada-balance, ada-playtest, ada-game-qa and ada-game-polish and check the upgrade and missing-data examples.

## Delivery and review

- [x] T006 Route T003–T005 from ada-game-builder and ada-autonomous-studio, extend NOTICE.md and verify discovery and prompt budget.
- [x] T007 Publish Editor/Documentation/AgentGameWorkflows.md through AgentCatalog.md, update AgentGuides/agent-tools.md, register with Editor/scripts/update-offline-documentation.py and regenerate Editor/Sources/AdaEditor/Assets/Documentation/catalog.json.
- [x] T008 Record Green and Refactor for T002, verify examples, run the applicable Ada profile and check convergence.

## Independent review and closure

After the implementation checks, obtain independent Ada review for the current snapshot. Import the verdict and verify Done against the final snapshot with the Ada runner. The review and Done reports record these decisions.
