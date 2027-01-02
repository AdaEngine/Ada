# Implementation plan

The synchronous presentation path in AdaRender owns a two-slot pool for synchronized macOS Metal windows. An acquisition reserves a slot. The drawable either makes it ready to present or returns it when released without submission. Enqueue ready slots by acquisition order on the existing ordered device queue. Return a submitted slot only once its SAGA ticket has completed. The Ada-only comparison uses the original pinned revision. The integration uses the merged SAGA change from PR #23.

SAGAWindow owns both the lease state and retirement. Resize removes unused attachments from the previous window size and drops unsubmitted reservations. In-flight slots retain their attachments through retirement. Surface removal observes all outstanding retirement tickets. Every transition that releases capacity or closes the window wakes waiters. The render world can suspend for a single window with exhausted capacity. When multiple windows are eligible, an exhausted window leaves its request pending and lets the others acquire.

Use the existing AdaTrace tracing facility for Ada presentation boundaries. Measure the SAGA backend gate directly with an instrumented local copy of the exact pinned revision. Report this instrumentation as a measurement build. Compare the same physical framebuffer, workload and presentation mode with the old and new Ada paths. Use a lightweight window and a GPU-loaded scene. Keep actual display callbacks, GPU ticket completion, and CPU wait measurements distinct.

## Scope

- AdaRender's SAGA window, macOS backend and render-world acquisition.
- Swift Testing coverage in AdaRenderTests and a real macOS Metal window probe.
- The existing Windowing and input article, Studio's offline entry, and the durable macOS design.
- Update the SAGA pin and the engine, Editor, and Perihelion lockfiles to the reviewed SAGA merge. Compare the combined result against the Ada-only measurements.

## Native drawable follow-up

Apply the synchronized macOS layer limit in `SAGAMetalRenderBackend.createWindow` after SAGA attaches the layer and before the Ada window is published. SAGA captures the original host limit on attachment and restores it on retirement. The SAGA revision and worker call remain the integration boundary. No lane or frame scheduling changes are required.

Record Red and Green using the native-window assertions in `SAGACommandCompletionTests`. Exercise the `SAGAMetalWindowTests` suite with Metal API Validation, including a real two-window workload. Check the online engine tooling guide and verify consistency of the existing offline catalog. Obtain independent review.
