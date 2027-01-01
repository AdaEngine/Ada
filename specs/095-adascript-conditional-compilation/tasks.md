# Tasks for AdaScript conditional compilation

## Setup and foundations

- [X] T001 Register exact files and DocC sources with the contributor runner. Preserve overlapping work in the baseline for this [plan](plan.md).
- [X] T002 Run the first Red on real module and backend selection in `Tests/AdaScriptCompilerCoreTests/AdaScriptConditionTests.swift`. Introduce `Sources/AdaScriptCompilerCore/AdaScriptConditions.swift` for [data-model.md](data-model.md) `Version.components`, `Context.configuration`, `Context.flags`, `Context.platform`, `Context.versions` and `Context.role`.

## User Story 1 — Strip inactive code

Goal and independent evidence are SC-001, SC-002, SC-005 and SC-007. Build both configurations, inspect artifacts and exercise malformed groups.

- [X] T003 [US1] Select active branches for [data-model.md](data-model.md) `Selection.sources` and `Finding.location` in `Sources/AdaScriptCompilerCore/AdaScriptConditionalCompilation.swift`, `AdaScriptModuleGraph.swift` and `AdaScriptNativeSourceBuilder.swift`. Run the same focused test for Green and Refactor, then add nesting and position cases.
- [X] T004 [US1] Cover configuration, flags, target choice and reload in `Editor/Tests/AdaEditorTests/EditorAdaScriptConditionTests.swift`. Route `Editor/Sources/AdaEditor/ProjectSystem.swift`, project builder, catalog, CLI and authoring through the selected input. Honor named targets and command overrides.
- [X] T005 [US1] Exercise and update generated sources in `Plugins/AdaScriptBuildPlugin/AdaScriptBuildPlugin.swift`, `Plugins/AdaScriptGeneratorTool/AdaScriptGeneratorTool.swift` and platform exports in `Editor/Sources/AdaEditor/Tooling/EditorAdaScriptNativeExporter.swift`, Apple and Windows exporters. Inspect both VM and native payloads.
- [X] T006 [US1] Cover target-aware Web and portable selection in `Tests/AdaScriptCompilerCoreTests/AdaScriptConditionTests.swift` and `Editor/Tests/AdaEditorTests/EditorPlayerProjectTests.swift`. Apply it to `Sources/AdaScriptCompilerCore/AdaWebPlayerBundle.swift`, Web project loading and `Editor/Sources/AdaEditor/Player/EditorPlayerProjectPackager.swift` with its receivers.

## User Story 2 — Adapt to independent releases

Goal and independent evidence are SC-003 and SC-005. Switch SDK and Studio independently and compare gameplay and tool execution.

- [X] T007 [US2] Exercise real game and tool behavior in `Tests/AdaScriptingTests/AdaScriptConditionRuntimeTests.swift`. Route runtime and release facts through `Sources/AdaScripting/GravityScriptModule.swift`, tool, command, generator and game hosts. Expose one engine identity to the SDK and its runtime.
- [X] T008 [US2] Use Studio release metadata for discovery, activation and commands in `Editor/Sources/AdaEditor/StudioTools/EditorStudioToolDiscovery.swift` and its host callers. Cover installed library and Studio version changes in `Editor/Tests/AdaEditorTests/EditorAdaScriptConditionTests.swift`.

## User Story 3 — Branch on the executing device

Goal and independent evidence are SC-002, SC-003 and SC-004. Compare a target floor and runtime versions in the same game.

- [X] T009 [US3] Test active runtime conditions and wildcard behavior in `Tests/AdaScriptCompilerCoreTests/AdaScriptConditionTests.swift` and the runtime suite. Lower VM and native predicates in `Sources/AdaScriptCompilerCore/AdaScriptAvailability.swift` and pass actual runtime facts through `Sources/AdaScripting/AdaScriptNativeAsync.swift` and native plugin execution.

## User Story 4 — Annotate and diagnose callable APIs

Goal and independent evidence are SC-008 and SC-009. Exercise aliases, guards, indirect calls and warning-only use.

- [X] T010 [US4] Capture Red and Green on `Tests/AdaScriptCompilerCoreTests/AdaScriptAvailabilityTests.swift`. Implement [data-model.md](data-model.md) `Callable.requirements`, guarded resolution and deprecation in `Sources/AdaScriptCompilerCore/AdaScriptAnnotationCatalog.swift`, `AdaScriptSyntaxParser.swift`, `AdaScriptReferenceIndex.swift` and related compiler files.
- [X] T011 [US4] Cover indirect calls and callbacks in `Tests/AdaScriptingTests/AdaScriptConditionRuntimeTests.swift` and protect VM and native callable entry in `Sources/AdaScriptCompilerCore/AdaScriptAvailability.swift` and runtime hosts.
- [X] T012 [US4] Publish diagnostics with matching locations from `Editor/Sources/GravityLanguageCore/GravityWorkspace.swift` and `Editor/Sources/AdaEditor/Tooling/EditorCLI.swift`. Exercise both modes and warnings in the editor suite.

## Delivery and review

- [X] T013 Publish and link `Sources/AdaScripting/AdaScripting.docc/AdaScriptConditionalCompilation.md`, the Studio and language guide updates and `Documentation/ArchitectureDecisions/0043-adascript-conditional-compilation.md`. Run the examples and documentation checks (SC-006).
- [ ] T014 Run owning suites, platform evidence, lint, preflight and the complete contribution profile. Converge against [spec.md](spec.md), send current evidence to independent review, resolve findings and verify Done.

## Dependencies and execution

Start T001–T003 with a minimal disabled import. Then carry selection through T004–T006. T007–T009 share context. T010–T012 depend on the condition parser and execution context. For each story, independent fixtures for packaging, tool discovery, OS comparisons and aliases can run in parallel with the corresponding isolated compiler tests. Keep writes to shared sources sequential. T013–T014 require all four stories. Record each behavioral cycle before editing the next slice.

## Phase 1: Convergence

- [X] T015 Apply the projected project context to the baseline and proposed sources in `Editor/Sources/AdaEditor/Agent/EditorAgentGravityMCPTools.swift`. Verify settings changes and unsaved content in `Editor/Tests/AdaEditorTests/EditorAgentScriptDraftTests.swift` per FR-010 and FR-011 (partial).
- [X] T016 Enable the pinned WASI libc declarations for the embedded Gravity target in `Package.swift` and verify a freshly compiled Web Player selects and runs the Web release code over HTTP per FR-004 and SC-002 (partial).

## Phase 2: Convergence

- [X] T017 Resolve omitted generator options from the active target in `Plugins/AdaScriptGeneratorTool/AdaScriptGeneratorTool.swift` and reject target-specific output without a destination. Cover explicit overrides, missing inputs and preservation of the previous output in `Tests/AdaScriptCompilerCoreTests/AdaScriptPackageGenerationTests.swift` per FR-002, FR-004, FR-011 and the SwiftPM generator decision (partial).

## Phase 3: Convergence

- [X] T018 Carry the active Web project's configuration and flags through `Editor/WebUI/src/adascript-drafts.js`, `Editor/WebUI/src/project-schemas.js` and `Tools/AdaWebPlayer/PlayerAgentBridge.swift`. Verify settings-only invalidation and unsaved content with `Editor/WebUI/test/adascript-drafts.test.mjs` and a running Web Player, then regenerate the checked-in native contract per FR-010 and FR-011 (partial).

## Phase 4: Convergence

- [X] T019 Validate selected and inactive target flags before standalone Web packaging in `Sources/AdaScriptCompilerCore/AdaWebPlayerProject.swift` and `Sources/AdaScriptCompilerCore/AdaScriptProjectSettings.swift`. Cover invalid settings in `Tests/AdaScriptCompilerCoreTests/AdaWebPlayerTests.swift` and verify the project and exported files stay unchanged after a failure per FR-003, FR-010 and FR-011 (partial).

## Phase 5: Convergence

- [X] T020 Respect the runtime language's word operators when proving an availability guard in `Sources/AdaScriptCompilerCore/AdaScriptAvailabilityFlow.swift`. Add mixed logical operators and bypassing alternatives to `Tests/AdaScriptCompilerCoreTests/AdaScriptAvailabilityTests.swift`. Preserve the separate directive grammar per FR-008, FR-014 and SC-008 (partial).

## Phase 6: Convergence

- [X] T021 Preserve explicit receiver types after assignment and across grouping parentheses in `Sources/AdaScriptCompilerCore/AdaScriptReferenceIndex.swift`. Verify resolved availability and deprecation in `Tests/AdaScriptCompilerCoreTests/AdaScriptAvailabilityTests.swift` for direct, grouped, reassigned and unresolved dynamic receivers per FR-014, FR-015 and SC-008 (partial).
- [X] T022 Prefer the export destination over host platform conditions in `Plugins/AdaScriptBuildPlugin/AdaScriptBuildPlugin.swift` and prevent a mismatched Swift target from using generated platform-specific sources in `Plugins/AdaScriptGeneratorTool/AdaScriptGeneratorTool.swift`. Cover target selection in `Tests/AdaScriptCompilerCoreTests/AdaScriptPackageGenerationTests.swift`, document the cross-build inputs and run a real Linux to Web SwiftPM build per FR-002, FR-004, FR-010, FR-011 and SC-002 (partial).
- [X] T023 Keep a Web draft's type, contract and runtime settings with its active target, validating target identities and flags before dispatch in `Editor/WebUI/src/project-schemas.js` and `Editor/WebUI/src/adascript-drafts.js`. Extend `Editor/WebUI/test/adascript-drafts.test.mjs` with invalid and disjoint profiles per FR-003, FR-010 and FR-011 (partial).

## Phase 7: Convergence

- [X] T024 Validate active imports before publishing generated and Web modules in `Sources/AdaScriptCompilerCore/AdaScriptModuleGraph.swift`, `AdaWebPlayerProject.swift` and `Plugins/AdaScriptGeneratorTool/AdaScriptGeneratorTool.swift`. Align CLI locations and verify failed publication preserves the previous result in `Tests/AdaScriptCompilerCoreTests/AdaWebPlayerTests.swift` and `AdaScriptPackageGenerationTests.swift` per FR-009, FR-010, FR-011 and SC-005 (partial).
- [X] T025 Resolve uses and predicates inside executable string interpolation in `Sources/AdaScriptCompilerCore/AdaScriptAvailabilityAnalysis.swift`, `AdaScriptReferenceIndex.swift` and `AdaScriptAvailability.swift`. Test guarded uses, escaped text, exact locations and real execution in `Tests/AdaScriptCompilerCoreTests/AdaScriptAvailabilityTests.swift` and `Tests/AdaScriptingTests/AdaScriptConditionRuntimeTests.swift` per FR-008, FR-014, FR-015, FR-016 and SC-009 (partial).
- [X] T026 Apply the same selection in `Sources/AdaScripting/AdaScriptUISource.swift`, `Sources/AdaScriptCompilerCore/AdaScriptViewProgram.swift` and `Editor/Sources/AdaEditor/Tooling/EditorAdaScriptPreviewTooling.swift`. Verify runtime predicates, protected preview callbacks and project-aware unsaved source in `Tests/AdaScriptingTests/NativeViewSessionTests.swift`, `PreviewActionTests.swift` and `Editor/Tests/AdaEditorTests/AdaScriptPreviewTests.swift` per FR-008, FR-010, FR-011, FR-014 and SC-008 (partial).
- [X] T027 Separate validation of portable games from sender-only guarantees in `Editor/Sources/AdaEditor/Player/EditorPlayerProjectPackager.swift` and `Tooling/EditorAdaScriptProjectBuilder.swift`. Exercise sender and receiver availability and unconditional errors with and without deferred choices in `Editor/Tests/AdaEditorTests/EditorPlayerProjectTests.swift` per FR-009, FR-010, FR-011 and SC-007 (partial).

## Phase 8: Convergence

- [X] T028 Make the approved Debug example exportable in Studio. In `Sources/AdaScriptCompilerCore/AdaScriptNativeSourceBuilder.swift` and `AdaScriptReferenceIndex.swift`, identify active references to the interpreter's global `print` after selection. Check the same sources in both configurations and distinguish user-defined names in `Tests/AdaScriptCompilerCoreTests/AdaScriptNativeImportTests.swift`. Verify with the Android exporter per FR-009, FR-010, SC-001 and SC-006 (partial).

- [X] T029 In `Plugins/AdaScriptGeneratorTool/AdaScriptGeneratorTool.swift`, keep the deployment floor of the active project destination when SwiftPM explicitly supplies that same OS. Test matching and different destinations and explicitly supplied minimums in `Tests/AdaScriptCompilerCoreTests/AdaScriptPackageGenerationTests.swift` per FR-007, FR-010 and SC-002 (partial).
- [X] T030 In `Sources/AdaScriptCompilerCore/AdaScriptConditionalCompilation.swift` and `AdaScriptModuleGraph.swift`, distinguish modules with destination-specific branches from stable modules when verifying shared imports. Verify stable missing and private bindings, namespace members and repeated aliases with receiver-specific files present per FR-009, FR-010 and SC-007 (partial).
- [X] T031 Keep earlier statically resolved method uses when a typed local or parameter is later reassigned in `Sources/AdaScriptCompilerCore/AdaScriptReferenceIndex.swift`. Verify conflicting assignments, local and parameter calls and repeated or captured uses in `Tests/AdaScriptCompilerCoreTests/AdaScriptAvailabilityTests.swift` per FR-014–016 and SC-008–009 (partial).
