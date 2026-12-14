# Studio responsiveness tasks

- [x] T001 Capture Windows Release main baseline on regenerated audit fixtures and retain raw samples.
- [x] T002 [US1] Reproduce hidden card and wire work and animation history overflow in Editor/Tests/AdaEditorTests/EditorNodeCanvasTests.swift. Record Red.
- [x] T003 [US1] Correct shared canvas invalidation, ordering, curve culling, group bounds and history in Editor/Sources/AdaEditor. Record Green, Refactor and run focused graph suites.
- [x] T004 [US1] Repeat matched graph measurements, verify visual and input parity and report SC-001 outcomes before proceeding to scenes.
- [x] T005 [US2] Reproduce expensive selection and affected scene paths in Editor/Tests/AdaEditorTests. Record Red for each defect.
- [x] T006 [US2] Address scene state updates and measured marker, mesh, CSG and preview costs under Editor/Sources/AdaEditor. Verify serialization, hierarchy, undo, tools, dependencies, Green and Refactor.
- [x] T007 [US2] Repeat warm idle, selection, drag, scroll and preview checks and report SC-002.
- [x] T008 [US3] Reproduce line and history work in Tests/AdaUITests. Record Red. Correct Sources/AdaUI text edit invalidation, record Green and Refactor and verify downstream editor behavior.
- [x] T009 [US3] Verify visual edits and compare large and small file response for SC-003.
- [x] T010 Update Editor/Documentation/WindowsPerformance.md, verify Editor/README.md navigation, links and examples. Publish SC-004 comparison data with limits.
- [ ] T011 Check convergence against all six requirements, run contribution validation, obtain independent review and verify completion.

## Convergence evidence

Windows Release, local main 9e8e03b7 with pre-existing edits, Swift 6.3.1, RTX 4070, SAGA Vulkan FIFO, 3840 × 2088 at 150%. The median of three captures is reported for each condition. Keep the fixture, capture CSVs, screenshots, traces, ranges, check outcomes and scripts together in the local StudioPerf-main.zip evidence bundle.

- FR-001–002 / SC-001. With six visible cards, horizontal pan improved from 11.36 to 73.00 FPS for 1,008 cards and 4.23 to 73.28 for 3,008. The latter p95 fell from 430.57 to 20.84 ms. The vertical 1,008 control reached 73.97 FPS. Grouped zoom fell from 684.67 to 46.05 ms. Index, history, gesture cancellation, mid-drag save and duplicate-draft regressions pass. Deleting the moving card also cancels its preview and undo restores the card without a phantom layout entry.
- FR-003–004 / SC-002. In 5,000-object JSON scenes with the inspector already open, worst display interval fell from 1,020.93 to 145.84 ms. Including initial inspector activation exposed a 409.77 ms outlier above the 250 ms budget. Keep it separate from steady-state measurements. In the isolated, consecutive control, hierarchy scrolling measured 60.79 to 61.49 FPS and idle 69.72 to 68.46. The longer mixed sequence instead showed scrolling at 76.55 to 67.46 FPS. JSON and YAML retained all entities and the last selection. Selection patches, transform dependencies, CSG, preview and mesh tests pass.
- FR-005 / SC-003. The 50,000-line file p95 fell from 618.48 to 174.28 ms. Measured visible changes near the beginning. Swift Testing checks beginning, middle, end, undo, Unicode and composition. The 1,000-line control improved from 99.35 to 91.13 ms.
- FR-006 / SC-004. Five matched Windows graph canvas captures have no RGB differences. Separate CPU and memory measurements and all runs are included in the bundle. Other builds occasionally ran on the host. Performance with thousands of simultaneously visible cards, macOS, mobile, touch and full platform parity remain unverified. The Windows guide example reproduces the text after newline normalization. Both navigation links resolve.

- FR-002 / FR-006 follow-up. Both 1 and 128 motion events per frame triggered up to 20 hierarchy row rebuilds before isolating the background. The same 539-object regression now measures at most 2, with highlight, layer reuse and clicks checked. A deletion before the first move also cannot restore a stale card layout. The 32 affected tests passed.
