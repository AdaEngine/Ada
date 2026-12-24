# Terrain source brush recovery verification

- **Slug**: terrain-brush-reload
- **Tested**: 2026-12-23
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: partial

## Checks Performed

The initial regression failed for palette loss and cold reload. The occupied repeat failed separately (brushRepeatRed.log). The complete rebuild passed 23 tests for viewport, source transactions and mesh placement (cleanBrush.log, batchFinal.log). Earlier mixed incremental test objects crashed before the clean build.

Two local probes in temporary copies of the user's saved 16-region Valley, radius 4, densities 0.15 and 4.58, measured from pointer input to the first applied instance delta and to the end of the save. Six new dabs published in 46–658 ms and saved in 219–860 ms. Two occupied repeats added no history entry. All four models remained available. See batchFinal.log and denseTrial.log. These figures exclude display presentation and cold file import.

On a disposable native Windows scene, paint, erase and another paint visibly changed the road. A diagnostic release build (trace2UiErr.log) measured 266 ms from handling the pointer to publishing the dense paint stroke, 831 ms to completing the document. The first erase took 6.55 s to publish, including 6.49 s waiting for the runtime edit. The inspector temporarily lost the card during refresh and recovered the selection. These timestamps exclude GPU presentation. The goal of subsecond response on every gesture remains unverified.

The headless replay starting with the erased version (firstTrial.log) published the first dense dab in 47 ms, saved in 545 ms, and retained four prototypes. The empty repeat did not create an undo step.

Local logs are under `.build-tools/dock063`. Independent review found no blocking defects after fixes. The contribution runner reports concurrent changes in specs/065-playground-rich-replies outside this task. No publication or CI result is claimed.

The intermediate build (trace9UiErr.log) updated placement data in 190–530 ms but submitted the first changed Storm Pass draw in 2.44–3.80 seconds. The optional preview callback regression failed without the bridge (previewMonitorRed.log). With the bridge the test observes the changed cells during a held erase, checks that no history entry exists yet and verifies withdrawal on cancel. The 23 viewport/authoring tests passed in monitorCancel.log. verifyStrokeSource.log is the separate local project harness, including a replacement and removal at a negative cell address. Two attempts to access the later Windows test window timed out. A release-only disposable test driver then replayed model-level pointer events in the running Vulkan editor using BrushCheck. The first run (trace11UiErr.log) exposed a busy save when the brush result preceded geometry readiness. That run does not count as a successful timing. After waiting for readiness, all 23 tests passed in monitorSaveGreen.log.

In trace12UiErr.log the terrain stayed in preparation and the test driver timed out. In trace13UiErr.log the editor did not process an edit during the wait, then the viewport changed size. The cause of these stalls is unresolved. The repeat using the same executable on the user's checkpoint succeeded in trace14UiErr.log. The Windows native test used a 246 by 550 scene view on Vulkan (RTX 4070) with the document already open. The timer starts in the viewport pointer handler. The first changed draw reached command submission in 61, 40, 71 and 41 ms (paint/erase at density 4.58 followed by paint/erase at 0.15). Document commits took 297, 251, 264 and 234 ms respectively. The renderer consumed all four saved versions in 674–780 ms. Counts went to 57, 27, 28 and 27. Four prototypes remained in the palette. These timings do not measure screen presentation, full-detail convergence, first import or 4K. The separate delivery executable was relinked without the test driver (productionSaveRelease.log). The compiler emitted a dataCorrupted diagnostic during compilation but returned success. The contribution check remains blocked by concurrent WebUI, PlaygroundAgent and specs 065 and 066 changes.
