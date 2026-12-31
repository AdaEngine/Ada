# Tasks: Playground workflows in native Ada AI chat

## Transport and conversation

- [x] T001 FR-001 Cover hosted response delivery in `EditorCloudAgentTests.swift` and capture the workflow-fence regression in `EditorAgentWorkflowTests.swift`.
- [x] T002 FR-001 FR-005 Add bounded shared payload validation, owner binding and completed-event transport in `Editor/Sources/AdaEditor/Agent/EditorAgentWorkflow.swift`, `EditorAgentA2UIStream.swift`, `EditorAgentModels.swift` and `EditorCloudAgentService.swift`. Verify interrupted and invalid frames.
- [x] T003 FR-002 FR-005 Persist goals and guard approval, dismissal and retry in desktop `EditorAgentViewModel.swift` and mobile `MobileEditorRootView.swift` and `MobileEditorChatState.swift`. Exercise reload, duplicate approval, owner mismatch and plan-only admission.

## Host workflows and presentation

- [ ] T004 FR-003 FR-005 Add manual feedback and native scenario assertions using `EditorPlayScenario.swift`, `EditorPlayScenarioRunner.swift` and `EditorAgentWorkspaceMCPTools.swift`. Exercise actual and expected observations and unsupported runtime routing.
- [ ] T005 FR-004 FR-005 Add verified role search and staged native import in `Editor/Sources/AdaEditor/Agent/EditorAgentWorkflowAssets.swift` using the existing Store client and archive importer. Cover retry, stale changes, cancellation and ownership in a temporary project.
- [ ] T006 FR-001 through FR-006 Render native workflow cards in `EditorAgentWorkflowCard.swift`, `EditorAgentTranscript.swift` and `EditorAgentTranscriptViews.swift`. Add the goal strip and routing in `EditorAgentSidebar.swift` and `MobileEditorWorkspaceView.swift`. Update `Editor/Sources/AdaEditor/Assets/Localization/en.json` and `ru.json`. Check the revised action hierarchy, plan details and navigation, compact glass composer, and required platform states.

## Convergence

- [ ] T007 SC-001 through SC-004 Update and validate the Agent Interface, A2UI and Mobile Agent Tools guides and offline catalog. Check the laboratory example, run contributor validation, capture rendered evidence and obtain independent review.
