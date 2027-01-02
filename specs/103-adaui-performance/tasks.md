# AdaUI performance tasks

## Baseline

- [x] T001 Preserve baseline binary, graphics and raw samples from Benchmarks/RealisticUI. Isolate measured action costs in the Windows release and record research.md.

## Shared runtime and local interactions

- [x] T002 [US1] Record Swift Testing Red, Green and Refactor in Tests/AdaUITests/EnvironmentPropagationTests.swift with a real node, equivalent parents, colliding values and a local proxy.
- [x] T003 [US1] Reduce redundant environment copying in Sources/AdaUtils/Environment/EnvironmentValues.swift and Sources/AdaUI/DSL/Nodes/ViewNode.swift. Validate owner tests, then measure the engine with the original screen.
- [x] T004 [US1] Check caret redraw and keyed edits in Benchmarks/RealisticUI/Sources/Benchmark.swift outside timing. Scope changes in Workspace.swift, Renderer.swift and Fixture.swift. Check the first scroll, typing cycle, wrap and phase coverage.
- [x] T005 [US2] Retain unchanged visible file rows in Benchmarks/RealisticUI/Sources/Panels.swift. Check selected rows, pointer delivery, zoom, resize, refresh and chat against real GPU captures.

## Evidence

- [x] T006 [US3] Verify nine images and benchmark assertions. Run benchmark tests and compare.py in Benchmarks/RealisticUI. Measure opposite-order pairs, matched chat, repeat scroll and investigate regressions. Record each gap and both milestone and parity status.
- [x] T007 [US3] Update Sources/AdaEngine/AdaEngine.docc/Articles/Developers/RealisticUIBenchmark.md, verify navigation, Windows commands, guide checker and DocC.
- [x] T008 Run owning tests and lint, convergence, contribution validation and independent review. Resolve findings and verify Done with the runner. Record blockers.

## Validation status

The task checkboxes record the requested work and validation attempts. Repository Done
remains blocked by the required platform matrix. The Windows benchmark is complete.
The goal of parity remains open for all eight comparable actions. Neither hover nor
individual diagnostic stage timings count toward that target.

- Original screen on the revised engine, revised screen, two opposite-order pairs,
  separate scroll and matched chat were measured on the RTX 4070. The blink and scroll
  milestone passed in both pairs. No median slowdown against the original exceeded 10%.
- The registered environment test failed on the old value and passed after the change
  and refactor. The original screen rebuilt 45 editor rows on blink. The smoke check
  now requires 0, 3 and 1 per step for blinking, scrolling and typing respectively.
- Nine primary PNGs match the preserved originals. Two diagnostic copies additionally
  matched at 16 edge states on the same updated engine. The offscreen-caret and
  initially hidden-caret checks exposed an initialization issue, corrected before the
  final release compiled the screen. Diagnostic builds were excluded from scores.
- Windows Swift Testing passed 856 normally and 8 separately with opt-in flags,
  including Vulkan and Mado. Nine Python tests, targeted SwiftLint, DocC via WSL
  with the Windows symbol graph, navigation and guide checks passed.
- Local evidence lives in .build-tools/realistic-ui-103 in the primary worktree.
  See final/results-ru.md, final/report.json, boundaries.md, diagnostic/checked.txt,
  owning-tests.log, extra-*.log and review.log. Platform coverage requires CI.

## Second pass with fixed screen composition

- [ ] T009 [US1] Test retained layer storage and ordered traversal including nested draw calls, inherited clips and changed versions in Tests/AdaUITests. Reduce copying in Sources/AdaUI/CoreUI/UILayer.swift, Render/UIGraphicsContext.swift and Plugins/UIPlugin+Render.swift.
- [ ] T010 [US2] Profile shared view updates, repeated layout and text work. Test proven equivalence and fallback with mounted views in Tests/AdaUITests or Tests/AdaTextTests. Change only the measured AdaUI paths or their AdaUtils and AdaText helpers.
- [ ] T012 [US1] Test interleaved glyphs and quads, clip edges, overflow and ordered reference pixels in Tests/AdaUITests/UIShapeGeometryTests.swift. Batch within one primitive range in Sources/AdaUI/Render, Plugins/UIPlugin+Render.swift and UI and AdaText WESL assets. Run the serialized SAGA validation suite before T011.
- [ ] T013 [US1] Test retained text, revised fills, fresh opacity and clips, leased geometry and earlier submissions on Vulkan in Tests/AdaUITests/UIShapeGeometryTests.swift. Update the AdaUI render plugin, UIDrawPass.swift, UIShapeGeometry.swift and internal recording helper. Check the release with real layers before T011.
- [ ] T014 [US2] Profile again. Test and reduce measured overhead in AdaUI graph construction, conditional identity, built-in layout and typed environment propagation where inputs can be proven equal. Retain all fallbacks and test mounted changes before T011.
- [ ] T015 [US3] Check opportunities to remove redundant row inputs in an isolated copy of Benchmarks/RealisticUI. Compare any accepted composition separately from the fixed control, preserving the root update, exact clipping and interactions. Include rejection evidence if no further change qualifies.
- [ ] T016 [US1] Test the GPU submission and pixel results of lists with nested clips and contiguous glyph runs in Tests/AdaUITests/UIShapeGeometryTests.swift. Update UIRenderTesselationSystem, UIDrawPass and the relevant internal helpers under Sources/AdaUI/Render. Validate the ordered fallback and rerun SAGA tests before T011.
- [ ] T017 [US2] Test glyph lookup and measured single-line placement in Tests/AdaTextTests. Profile and improve the measured costs in Sources/AdaText/Text/Font/FontHandle.swift and TextLayoutManager.swift. Keep only the changes supported by the evidence.
- [ ] T018 [US2] Check repeated measurements and unchanged row updates in mounted tests in Tests/AdaUITests. Reduce work under Sources/AdaUI/DSL where supported by the trace. Verify resize, scroll, input and retained content before T011.
- [ ] T019 [US1] Test the GPU submission and fallback behavior of longer image sequences and custom render items in Tests/AdaUITests/UIShapeGeometryTests.swift. Update the AdaUI render helpers and companion image shader if safe. Run SAGA and compare complete frames, geometry and interactive state.
- [ ] T020 [US2] Profile common redraw and paragraph updates in the retained control. Improve measured costs in Sources/AdaText and Sources/AdaUI/Render with targeted coverage in Tests/AdaTextTests and Tests/AdaUITests. Keep only changes with evidence of a benefit.
- [ ] T021 [US2] Profile repeated view construction, measurement, placement and drawing across actual scroll, editing, zoom and resize actions. Reduce the measured work under Sources/AdaUI/DSL with mounted tests for invalidation, changing content and real interaction. Keep the existing public behavior.
- [ ] T022 [US1] Profile the production UI pass with small and large changes. Test and reduce repeated item creation, packing and copying in Sources/AdaUI/Plugins/UIPlugin+Render.swift and Sources/AdaUI/Render. Preserve the retained and ordered paths with Tests/AdaUITests/UIShapeGeometryTests.swift and actual SAGA output.
- [ ] T023 [US2] Trace changing text, layout and styling on real editing, wrapping and zoom. Cover correctness in Tests/AdaTextTests and Tests/AdaUITests and improve the measured steps in Sources/AdaText and Sources/AdaUI/DSL. Keep user style changes, scale and fallback handling observable.
- [ ] T024 [US2] Profile small and large view changes under Sources/AdaUI/DSL and CoreUI. Reduce repeated traversal, updates and allocation where safe. Add mounted checks in Tests/AdaUITests for changed layout, state, events and observation. Confirm identical output for normal and edge actions.
- [ ] T025 [US1] Recheck the submission cost on the active GPU. If beneficial, reduce repeated preparation or redundant state changes in the existing AdaUI render path with tests in Tests/AdaUITests. Include the relevant UI or text WESL assets only where needed. Check default and custom pipeline behavior and repeat the serialized GPU suite.
- [ ] T011 [US3] Compare the updated engine with both preserved screens. Repeat T006–T008 and disclose gaps for each comparable action, platform limits, and attribution in the report.
