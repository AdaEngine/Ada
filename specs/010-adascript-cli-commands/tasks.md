# Tasks — AdaScript CLI Commands

## Project command execution

- [x] T001 Record Red and Green for live workspace project lookup in `Editor/Tests/AdaEditorTests/EditorCLITests.swift` and implement lookup in `Editor/Sources/AdaEditor/Tooling/EditorCLIInvocation.swift`. Covers FR-003 and project selection.
- [x] T002 Record Red and Green for compiler declaration discovery, annotation restrictions, context and parameter types. Implement the schema in `Sources/AdaScriptCompilerCore/AdaScriptCommandSchema.swift` and register the annotation in the compiler catalog. Covers FR-001, FR-002 and FR-005.
- [x] T003 Execute validated functions in the existing bounded runtime profile. Test returned values, invalid inputs, script failure and staged creates. Cover FR-005 and FR-006.

## Discovery and live workspace

- [x] T004 Connect saved command discovery, argument validation and execution through `EditorCLIWorkspace`. Test additions, removal, invalid and duplicate declarations, isolated project selection and built-in compatibility. Covers FR-001 through FR-007.
- [x] T005 Commit valid scene operations as one undoable edit and exercise rejection after invalid output, stale revision, or deadline. Covers FR-006 and the live scene scenarios.

## Handoff

- [x] T006 Update the Studio CLI guide, editor README navigation and durable CLI design. Regenerate and check the offline catalog.
- [ ] T007 Run Refactor and owning tests plus staged CLI examples on Windows and macOS. Run contribution verification, perform convergence and obtain independent review.
