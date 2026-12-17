# Tasks · Native AdaScript views

- [X] T001 [US1] Record parser Red for generic panel and nested ForEach in Tests/AdaScriptCompilerCoreTests/NativeViewDeclarationTests.swift. Add declaration parsing in Sources/AdaScriptCompilerCore and run Green and Refactor.
- [X] T002 [US1] Validate and lower expressions, conditionals, labels, key paths, typed and multi-slot builders. Check invalid signatures, recursive expansion and diagnostics (FR-01–02).
- [X] T003 [US1] Export native views through AdaEngineMacros, AdaUIDescription signatures and frozen AdaUI factories. Test linking, zero name lookups, missing capabilities and modifier order (FR-05).
- [X] T004 [US1] Implement detached AdaScripting evaluation, placement, subviews, native composition and state. Test focus and lexical actions in both directions (FR-03).
- [X] T005 [US3] Implement keyed ForEach, sections and lazy List. Test 10,000 rows, duplicates, reorder, branch changes and reload during scrolling (FR-04).
- [X] T006 [US2] Connect ECS snapshots, input consumption, bindings, scoped action routing and post-camera overlays in AdaScene and hosts. Test battle restart and disposal (FR-06).
- [X] T007 [US2] Integrate legacy .ui, script composition, fonts, Preview, Studio Web validation and AdaWebPlayer packaging. Test imported projects, Cyrillic, mouse, touch, keyboard, frames and standalone export (FR-07).
- [ ] T008 Verify SC-01–04 on desktop and browser, document replacement ADR and enable only accepted paths. Publish NativeGameUI.md, DocC Topics and Studio recipe links. Compile examples and verify DocC.
- [ ] T009 Run contribution validation, converge, independent adaengine-review and done verification. Expand exact scope and record production Red/Green/Refactor before completing each behavior.

## Phase 1: Convergence

- [X] T010 Unify native signature validation and Preview diagnostics across compiler and hosts per FR-01, FR-02 and FR-05
- [X] T011 Verify subview reordering, mixed sections and stale generations during scrolling in AdaUI per FR-03 and FR-04
- [X] T012 Exercise nested writable bindings and gameplay input suppression in AdaScene per FR-06
- [X] T013 Verify bidirectional document composition, project fonts and a standalone battle export per FR-07 and SC-02

