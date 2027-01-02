# Implementation tasks for AdaUI and Studio responsiveness

## Foundation

- [x] T001 Record the Windows configuration and baseline suite results in `specs/073-adaui-studio-performance/results.md`. Preserve the same fixture, screen, camera, scale, quality and build flags for paired runs.
- [x] T002 Capture the production-path Red tests for the [offscreen row assessment](../../.specify/bugs/offscreen-row-stalls/assessment.md) in `Tests/AdaUITests/LazyVStackTests.swift` and `Editor/Tests/AdaEditorTests/EditorAnimationTimelineInteractionTests.swift`.

## US1 · Resize panels (P1)

- [x] T003 [US1] Correct the viewport range in `Sources/AdaUI/DSL/LazyVStack.swift`. Verify shrink, overscan, target scrolling, measured heights and clamp recovery.
- [x] T004 [US1] Record failing tests for redundant size probes, retained state and final pointer placement under `Tests/AdaUITests` and `Editor/Tests/AdaEditorTests/EditorWorkspaceResizeTests.swift`.
- [x] T005 [US1] Bound redundant measurement and storage in `Sources/AdaUI/DSL`. Preserve nil proposals, animation, wrapping, invalidation and fresh geometry. Check Green and Refactor.
- [x] T006 [US1] Exercise left, right and bottom handles with real Studio input in `Editor/Sources/AdaEditor/UI/Editor`. Limit unnecessary reevaluation, preserve focus, collapse, capture and release, and check clean layout counts.
- [ ] T007 [US1] Measure CPU work and presented motion for ordinary, scene and Animator documents. Record p95, p99, pauses and physical endpoint accuracy in `specs/073-adaui-studio-performance/results.md`.

## US2 · Edit animation (P1)

- [x] T008 [US2] Correct empty channel selection and bound drawing, hit tests and marquee by visible rows and times in `Editor/Sources/AdaEditor/Animation/EditorAnimationTimelineModel.swift` and `Editor/Sources/AdaEditor/UI/Editor/EditorAnimationTimeline*.swift`. Capture Green and Refactor for T002 after T003.
- [x] T009 [US2] Test real preview state, dense interaction, imported modes, clip changes, cancellation and reversible edits in `Editor/Tests/AdaEditorTests`. Record a failing regression before changing the preview or hierarchy.
- [x] T010 [US2] Remove measured duplicate rig, clip or pose work in `Editor/Sources/AdaEditor`, respecting existing model and clock ownership. Rerun tests and check real sampled poses, source bytes and camera.
- [ ] T011 [US2] Measure 80,000 keys and a many-bone fixture. Report selection and scrub distributions and longest gaps in `specs/073-adaui-studio-performance/results.md`.

## US3 · Open and edit scenes (P1)

- [x] T012 [US3] Measure real preparation, selection, dragging and release. Add production-path tests for the identified redundant work and preservation of unaffected source in `Editor/Tests/AdaEditorTests`.
- [x] T013 [US3] Reuse valid preparation in `Editor/Sources/AdaEditor` and reduce synchronous processing of large scenes. Verify dirty files, replacement, errors, close, stale revisions and edit guards.
- [x] T014 [US3] Bound work for live transforms and release in `Editor/Sources/AdaEditor`. Verify cancellation, undo, redo, save and reopen against real files. Record Green and Refactor.
- [ ] T015 [US3] Repeat cold and warm opens, wide and skinned scene edits and 1,000/10,000-entity interactions. Report first image, edit readiness, pauses and memory in `specs/073-adaui-studio-performance/results.md`.

## Verification

- [x] T016 Update `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioSceneLoading.md` and `StudioAnimationAuthoring.md`. Check the example and navigation in `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`, the links and the offline guides.
- [ ] T017 Verify regression coverage, record bug fix and reproduction results in `.specify/bugs/offscreen-row-stalls`. Run the Ada contribution profiles and runtime/platform checks. Explain remaining limits.
- [ ] T018 Converge the implementation against the approved scope in `specs/073-adaui-studio-performance`. Request a separate Ada review of the final diff and evidence. Resolve findings, revalidate and verify both tasks.

T001 and T002 precede behavioral changes. The three stories can be measured independently. T003 and T008 share regression evidence. T016–T018 follow all three stories.
