# Native runtime extension tasks

- [x] T001 Confirm approved design, scope, user documentation, requirements review and analysis.
- [x] T002 Write and run the reference package build test before implementing `Tools/NativeExtensions/package_extension.py` and the two examples.
- [x] T003 [P] Implement and exercise the C header and Windows loader in `Sources/CAdaNativeExtension/`, plus the package target in `Package.swift`.
- [x] T004 Implement API validation and typed namespace projection in `Sources/AdaScriptCompilerCore/AdaScriptNativeExtensionAPI.swift`. Verify two distinct extension modules and invalid argument diagnostics in the compiler suite.
- [x] T005 Bind extension invocations and lifecycle in `Sources/AdaScripting/AdaScriptNativeExtensions.swift` and `AnnotatedGravityScriptPlugin.swift`. Exercise calls through the real VM.
- [x] T006 Implement project-scoped ZIP, state, approval and verified snapshot in `Editor/Sources/AdaEditor/StudioTools/EditorNativeExtensions.swift`. Test with actual temporary project directories, rollback and copied-project approval.
- [x] T007 Project declarations into the project builder and Gravity workspace. Pin the snapshot through the existing player launch, reload and Windows export. Block unsupported game paths.
- [x] T008 Mount the approved settings controls and bilingual feedback. Verify Windows interaction and localization.
- [x] T009 Deliver the user guide, navigation, working examples, ADR and documentation checks.
- [x] T010 Run both packages in a fixed player build and independently relocated export. Exercise disabled and failure behavior and the Steamworks 1.x regressions.
- [ ] T011 Converge and complete contribution validation with independent review and truthful Done evidence.
