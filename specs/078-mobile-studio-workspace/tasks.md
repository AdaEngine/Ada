# Tasks for the mobile Studio workspace

All mobile filenames below are relative to `Editor/Sources/AdaEditor/UI/Mobile/`. Test files live in `Editor/Tests/AdaEditorTests/`.

## Setup

- [x] T001 Confirm the approved revision, visual references, platform ownership and existing workspace routes. Register scoped paths with the contribution runner.

## Project library and editing

- [x] T002 [US1] Record Red, Green and Refactor for persisted recency and existing project compatibility in MobileWorkspaceTests.swift, MobileEditorProject.swift and MobileEditorProjectStore.swift. Cover search and real temporary projects.
- [x] T003 [US1] Separate new project creation from reads in MobileAdaScriptProjectService.swift. Test missing scenes, resolution and save conflicts in MobileWorkspaceSessionTests.swift. Route project and file opens through MobileEditorWorkspaceSession.swift, MobileEditorRootView.swift and MobileEditorFileScreen.swift.
- [x] T004 [US1] Present project previews and search in MobileEditorHomeScreens.swift, using MobileEditorComponents.swift and the mobile theme in ../Editor/Theme.swift.
- [x] T005 [US1] Bind selection, transforms, history, save errors and viewport tools in MobileEditorSceneEditor.swift and MobileEditorTransformInspector.swift.

## Adaptive workspace

- [x] T006 [US2] Test adaptive bounds and implement the phone, landscape and Duo workspace in MobileEditorWorkspaceView.swift and MobileEditorDuoWorkspace.swift. Keep drafts and selected documents through layout changes.
- [x] T007 [US2] Implement touch labels and selected icon capsules in MobileEditorNavigation.swift and ../Community/MobileEditorHomeTabs.swift. Preserve side rail navigation and verify gesture delivery.

## Agent, files and game

- [x] T008 [US3] Connect real sessions, Files, failure states and editor routing in MobileEditorFilesScreen.swift, MobileEditorWorkspaceView.swift and MobileEditorRootView.swift.
- [x] T009 [US3] Connect Play, pause, resume, restart, close and feedback in MobileEditorPlayScreen.swift and ../Editor/EditorAdaScriptProjectRuntime{Session,View}.swift.

## Delivery

- [x] T010 Localize en.json and ru.json under Editor/Sources/AdaEditor/Assets/Localization. Update Editor/Documentation/AgentGuides/mobile-cloud.md, Editor/Documentation/Design/iPhoneDuo/mobile-workspace.md and the StudioMobileWorkspace guide, Topics, navigation and offline snapshot specified in plan.md.
- [ ] T011 Run the walkthrough and native validation, compare captured views to visuals, execute DocC and localization checks, run convergence and full contribution review, request independent Ada review and verify Done.

## Phase 1: Convergence

- [x] T012 Expose every completed file change in MobileEditorWorkspaceView.swift, validate project membership and handle missing files per US3/AC1 (partial)
- [x] T013 Localize the capture timeout in MobileEditorPlayScreen.swift and the English and Russian catalogs per FR-006 (partial)
