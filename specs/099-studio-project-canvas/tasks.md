# Tasks · Studio Project Canvas

Source paths below are repository-relative. References to the **Editor UI** and **Editor Agent** refer to `Editor/Sources/AdaEditor/UI/Editor/` and `Editor/Sources/AdaEditor/Agent/`. Tests live under `Editor/Tests/AdaEditorTests/`. Before editing, register the exact paths touched by the current slice with the contribution runner. Capture a behavioral Red, Green and Refactor for each testable slice.

## Phase 1 · Canvas document and board (US2, SC-005)

- [x] T001 [US2] Add `Editor/Tests/AdaEditorTests/EditorCanvasDocumentTests.swift`. Reproduce the missing New File kind and named tab behavior with two Canvas files and one scene in a real project folder. Cover duplicate open, Save, Save All, close/reopen, invalid format and independent board state. Record Red through the normal entry points.
- [x] T002 [US2] Add file type routing in `Editor/Sources/AdaEditor/UI/Editor/EditorNewFileKind.swift` and `Editor/Sources/AdaEditor/UI/Editor/EditorProjectFileAppearance.swift`. Integrate a versioned Canvas document with `EditorViewModels.swift`, `EditorWorkbenchViewModel+Documents.swift` and `EditorCenterWorkbench.swift` under Editor UI. Use the normal workbench save, dirty-close and file selection paths. Complete Green and Refactor for T001 (FR-003).
- [ ] T003 [US2] Add `Editor/Tests/AdaEditorTests/EditorCanvasBoardTests.swift` for text and table editing, document links, supported asset preview/open, Context ordering, duplicate input resolution, cycle rejection, rename/missing files and relink. Build the owner in `Editor/Sources/AdaEditor/UI/Editor/EditorCanvasBoardView.swift` and reuse the graph geometry, focus and selection path in `EditorNodeCanvas.swift`. Verify edits across tab switches and save/reopen (FR-004, FR-006, FR-010).
- [ ] T004 [US2] Add `Editor/Tests/AdaEditorTests/EditorCanvasClipboardTests.swift` and implement typed paste/drop routing through `Editor/Sources/AdaEditor/UI/Editor/EditorCanvasClipboard.swift` and existing project import in `EditorViewModel+ProjectFiles.swift`. Use platform adapters for native images and files. Cover focus in editable text, external import versus project reference, plain text, URL and real Windows/macOS clipboard (FR-005).

## Phase 2 · First run and capability selection (US1)

- [ ] T005 [US1] Add `Editor/Tests/AdaEditorTests/EditorCanvasOnboardingTests.swift` for the found/ready/setup/unavailable states, skipped optional steps, persisted choice and returning through Settings. Cover discovery from the current host and image eligibility fixtures. Verify that discovery leaves provider permissions in their existing state and starts no generation or installation.
- [ ] T006 [US1] Wire skippable media and agent setup through `Editor/Sources/AdaEditor/UI/ProjectOpeningView.swift` and `ProjectOpeningViewModel.swift`. Reuse `EditorAgentCatalogService.swift` and `EditorCodexImageGeneration.swift` under Editor Agent and `EditorImageProviderSettings.swift` under Editor UI. Preserve project-level authorization and display only supported provider choices for each capability (FR-001, FR-002, SC-001).

## Phase 3 · Image, model and scene output (US2, US3)

- [ ] T007 [US2] Add `Editor/Tests/AdaEditorTests/EditorCanvasGenerationTests.swift` for real Context-to-output dispatch using a controlled provider. Cover one compatible image source, rejecting incompatible input before dispatch, repeated/retried/cancelled or stale runs and validated GLB output.
- [ ] T008 [US2] Add Canvas request coordination in `Editor/Sources/AdaEditor/Agent/EditorCanvasGenerationService.swift`. Reuse `EditorAgentImageToolService.swift`, `EditorAgentGeneratorToolService.swift` and the existing import/validation path. Bind prompts, inputs, readiness, jobs and result references to the selected node in `EditorCanvasBoardView.swift`. Complete T007 through the board's normal Generate action (FR-006 to FR-008, SC-002 and SC-003).
- [ ] T009 [US3] Add `Editor/Tests/AdaEditorTests/EditorCanvasSceneTests.swift`. Exercise actual preview/save/open of a draft with a linked GLB, conflicts, failed publication, retry and explicit placement with undo into another scene.
- [ ] T010 [US3] Connect scene nodes to `EditorAgentSceneToolService.swift` in Editor Agent and ordinary scene/document and model placement operations in Editor UI. Keep draft preview separate until Save scene and focus the published file's tab. Derive displayed usage from authored scene references. Apply existing scene edits through the command revision/undo path (FR-009, SC-003).

## Phase 4 · Delivery and evidence

- [ ] T011 Complete English and Russian strings in `Editor/Sources/AdaEditor/Assets/Localization/en.json` and `ru.json`. Render first run, independent tabs and Canvas states in staged Windows/macOS Studio. Exercise focus, keyboard alternatives, narrow windows and the [production walkthrough](quickstart.md) (FR-010, SC-004).
- [ ] T012 Author `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioProjectCanvas.md`, add navigation to `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`, and register the article in `Documentation/DocCTheme/guides.json`. Update the generated offline help through its normal generator. Validate the example, DocC, offline and guide navigation.
- [ ] T013 Run the owning suites and Spec Kit converge, collect reviewer-ready runtime and platform evidence, run the Spec Kit Review gate, obtain independent Ada review and repeat affected checks. Close with the Spec Kit Done gate after accepted evidence.

Phases 1 and 2 have independent acceptance. Image and model jobs depend on the document, Context and capability contracts. Scene generation and placement then reuse the model result. Documentation exercises the completed production flow.
