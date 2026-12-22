# Coverage

- **Result**: ready

| ID | Category | Severity | Location | Resolution |
|---|---|---|---|---|
| A1 | Camera | Advisory | spec.md Edit and FR-003, tasks.md T002 | Replace the previous 18–22 continuity assertion with continuity within shots and an explicit cut at 18. Retain all other clock and clearance checks. |
| A2 | Lighting | Advisory | FR-002, plan.md paragraph 3 | Fog rays must cover the sky as well as terrain. Test foreground depth from flight. |
| A3 | Validation | Advisory | SC-003 and T006 | Existing global GI failure is tracked separately. Report GPU checks and their status. |

T008 gives visual quality priority as requested. Keep the existing cover model and edit, extend the visible turf and check silhouette detail in direct flight renders. No further performance tuning or new measurements are requested. Preserve the measured builds separately.

T007 closes the implementation gaps identified in the first review. It preserves the approved camera, duration and six independent wheel contacts. Measure the actual mesh clearance under the chassis transform and compare the view looking straight up from within and above the same low cloud.

T001 protects the in-contract beacon. T002 covers FR-003, FR-004 and the timeline part of SC-002. T003 covers FR-001, FR-002 and SC-001. T004 covers FR-005 and playback in SC-002. T005 covers guide delivery. T006 covers SC-003, validation and independent review. No design blockers.

## Implementation evidence for review

- SC-001. SAGA Vulkan flight frames for both walls, the ravine, motion, pause and reset are under .build-tools/storm-pass/nap-tour. Highlands-Turf.png pairs the previous west view in high-tour-refactor with the new one. T008 adds shoots anchored to the crown triangles, a five-by-five grid of live patches, uneven distance blending and skylight on shaded terrain. The close geometry falls away with distance. Exposed steep faces keep bare rock. The terrain proxy omits fine stone edges.
- SC-002. The release run passed 39 tests. The one deferred flight test, highlandTour, passed separately. Highlands-Check.txt compares 20 uncompressed frames at 1080p including both sides of all five edits. Highlands-Cuts.png shows each pair. The beacon regression renders both directions. The original square droplet silhouettes were visible in the wheel shot and have a dedicated Red, Green and Refactor cycle. The wheel excerpt has 180 frames. The full film has 1800.
- SC-003. Measured-Highlands-FPS.md gives queue throughput and times for the native RTX 4070 runs on T007, archived in Measured-Highlands-Windows.zip. The user prioritised visuals after those runs. T008 has no new timing results. Highlands-Earlier-FPS.md keeps the pre-review results, including the 4K series that missed the 5% goal and the repeat at 139.00 FPS. Both segments met their rate floors. These are measurements of this machine only.
- Validation. SwiftLint for the scoped Swift files and DocC conversion passed. The StormPass article appears in AdaEngine and the offline guide. The Windows host uses Swift 6.3.1. Swift 6.3.2 and Metal checks are unavailable. The focused renderer run logged 56 passes, two skipped tests and the same pre-existing temporal GI failure as the baseline at Render3DScreenProbeTemporalTests.swift line 203. The full renderer gate remains open. See high-render-tests.log and gpu-repeat.log. Task checkboxes record execution, not independent approval.

## Review follow-up

The tyre and cloud tests failed before the changes. At 60 Hz the lowest gap was -0.1604 m. The revised arches add 0.19 m clearance and the centre deck is narrower under them. All six wheels clear the fenders throughout the approach. The two additional local intervals sample inside the first 152 m along a long ray at cloud elevations. At five positions the centre of the zenith view was indistinguishable from clear air in the first test. The resolved flight run shows different extinction inside the banks and above them. See the paired inside and above frames and the T007 test logs. The full GPU gate remains separate.

## T009 follow-up

The existing canopy uses seven-sided rings with long planar edges. Nearby fescue has single straight triangles and the ridge repeats a broad angular bend. T009 covers FR-001 and SC-001 using finer rounded outlines, more small shoots, varied widths and curved growth. The approved field, shot, timing, controls and plant distribution remain unchanged. Preserve all prior evidence in the main checkout. Continue in the dedicated turf worktree to avoid unrelated Playground edits.

## T009 and T010 results

The curved blade and rounded crown checks failed on the old meshes and passed after the geometry changes. The bank check first found no scanned geometry, then all eight planted groups with in-range UVs and valid indices. Swift tests also check damaged input and the original bank without the optional pack. See flora-*.log and nordic-*.log under D:/Development/AdaEngine/.build-tools/storm-pass. T010 implements the offline material and near geometry tuning allowed by FR-001. The 15 user-supplied downloads are listed in the package guide. They are private and remain outside the repository. The local pack is generated by Tools/prepare_nordic.py, excluded from git, and only needed for the enhanced look.

This isolated tree carries the final 055 work for the combined review. The live working copy supplies the local scans for the release and tests. Inspect Nordic-8.png and Nordic-16.png, the field-tour views, FieldWear-26.png and FieldWear-Check.txt in the same evidence directory. The captures use Windows 6.3.1 and RTX 4070 Vulkan. SwiftLint, DocC conversion and offline refresh are local. Performance measurement stays deferred per direction. The unavailable Metal and Swift 6.3.2 checks and the separate screen probe temporal GI failure remain open.
