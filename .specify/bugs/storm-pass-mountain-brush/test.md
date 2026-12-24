# Bug Verification: Missing mountain brush

- **Slug**: storm-pass-mountain-brush
- **Tested**: 2026-12-24
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

In .build-tools/terrain-hover, the original project produced a missing height in ridge-red.log. The same fixture starting at the valley then flying to the ridge read the referenced manifest, resolved a hover under the projected screen point, generated contour commands and saved three instances in (-3,-4). See ridge/flight6.log and the recorded TDD runs on RidgeFixture before and after the Main.ascn switch. The camera name in the first flight harness was corrected to SceneView_Camera before testing. The 120-region grid retains the 27 existing instances and four mesh references. The Windows Vulkan build launched with Valley-Mountains.aterrain. Independent review verified the region files and sample heights. Windows pointer verification on RidgeQA at the supplied camera position produced the visible contour in ridge/mountain-brush.jpeg and saved a height--3--4 region and edit-2b0409e0-4e5d-4954-958f-a7d932306abf.aterrain. The QA copy is isolated from Mountain. The two-camera regression failed on the old streaming path in ridge/streamRed.log and passed in ridge/streamGreen.log. The final @Res and disconnect version passed 29 tests in four suites in ridge/testFinal.log, including a sculpting test that failed once during parallel compilation. The real flight test passed again in ridge/realFinal.log. Contributor-wide lint and checks are tracked separately.


Native readback found four new instances from the Windows click. The three instances above are from a different point tested by the headless harness. The Mesh Terrain Raise test reproduced separately on both the previous and current build (ridge/sculpt-*.log), including in the sequential rerun (ridge/serialFinal.log). A diagnostic copy logged a surface at Y=5.399997 at sample 56, above the old downward ray origin of Y=5 (ridge/sculptProbe.log). The test now casts from Y=100 while retaining all assertions and the real brush loop. See ridge/verified.log for the repeat on the final sources.
