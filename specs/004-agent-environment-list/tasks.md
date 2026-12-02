---
description: AdaEngine implementation tasks tied to behavioral evidence
---

# Tasks for Agent Argument and Environment Lists

## Setup

- [x] T001 Record the approval and register the exact Editor source, test, localization, and guide paths.

## User stories

- [x] T002 [US1] [US2] Capture Red using the real ACP Settings page in `Editor/Tests/AdaEditorTests/EditorAgentGlobalSettingsTests.swift`.
- [x] T003 [US1] [US2] [US3] Implement draft add, edit and remove behavior in `EditorAgentSettingsStore.swift`, `EditorAgentViewModel.swift`, and the two native settings views.
- [x] T004 [US4] Implement per-field validation, focus, localizations and atomic save. Verify the existing settings test and the saved settings/launch regressions in the Editor test target.
- [x] T005 [US1] [US2] [US3] [US4] Record Green and Refactor for the focused UI regression. Exercise narrow layouts, keyboard operation and launch payloads.

## Delivery and review

- [x] T006 Update `Editor/Documentation/AgentCatalog.md` and its navigation in `Editor/Documentation/AgentGuides/agent-tools.md`. Verify examples and guide freshness.
- [ ] T007 Run Editor review validation, capture affected native renders and account for gaps.
- [ ] T008 Obtain independent review of the final change and verify Done.
