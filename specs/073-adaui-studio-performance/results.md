# Studio responsiveness measurements

The production baseline is `ebb6bc12b5dbc7d56a31644634de794db70afaa3`. The two builds share the same toolchain, dependencies, fixtures, viewport quality and display settings. The comparison uses the unmodified production sources in a local archive with the same benchmark drivers copied into the test target. [Reproduction steps](quickstart.md) and [budgets](spec.md#success-criteria) describe the workloads.

## Host and fixtures

Windows x64, Ryzen 9 7900X, 32 GB RAM, GeForce RTX 4070, Swift 6.3.1, MSVC 14.44. The primary panel is 3840 × 2160 at 144 Hz. All native drag captures use the primary display. The secondary display runs at 60 Hz. A rate of 120 distinct positions per second allows 8.33 ms per frame.

- The project fixture is a disposable copy of Skeletal Garden. Its Main.ascn is 1,293,462 bytes, with 539 authored entities, 1,537 runtime entities and 212 distinct model imports.
- The panel harness mounts the real Studio window content at 1920 × 1080 with a text file or a 1,000-entity wide scene. Each divider makes 80 measured moves and returns to the start.
- The transform harness measures 12 selections and 120 pointer moves on 1,000 and 10,000 entities. It checks the number of commits and decodes the final scene. The animator harness uses GardenRobot.glb, an 80,000-key clip and a scrolled 256-channel fixture.

## Diagnostic runs

These Windows Debug observations localized the problems. Compilers were active during some runs. They are separate from the matched Release comparison. Swift Testing times measure main-actor work including the harness. They exclude GPU execution and display scanout.

| Workload | Observation before the targeted change |
| --- | --- |
| Shrink a scrolled list from 10,000 to 2,000 rows | Both estimated and explicit heights built all 2,000 rows for a five-row viewport. The regression checks allow up to ten. |
| Resize a constrained frame | 81 redundant child measurements. The scroll view added 42 cross-axis probes. |
| Release the left, right or bottom divider | All six mouse and touch cases missed the final coordinate. |
| Select three row centers in a scrolled timeline | 128.75 ms for one update. The empty rotation row could move a translation key from 1.0 to 1.2667 s. |
| Load the Garden preview | Document request 8.99 ms, decoded at 1.182 s, ready at 6.366 s. The largest interval between nominal 20 ms main-actor ticks was 562.8 ms. |
| Transform on 1,000 / 10,000 entities | Drag p95 0.137 / 1.528 ms. Release 1.569 / 20.600 s. Full encoding also removed an unrelated YAML comment. |

The initial row regression was reproduced in contribution run `tdd-1798274441802014600` and passed in `tdd-1798275301649315100`. One short marquee update then took 0.367 ms. The frame, input and document checks reproduced the separate failures in `tdd-1798276168052945400`. The subsequent AdaUI run passed 762 tests in 119 suites.

The first feature cycle passed in `tdd-1798277484862752700` and was checked again in `tdd-1798296362283778300`. The first row fix was rechecked in `tdd-1798296366917589900`. The later Red runs `tdd-1798298272754446200` and `tdd-1798298275954749400` added a scene replacement during a live drag, disabling a live layer cache, a viewport entirely in inter-row spacing, collapsed rows and fractional heights.

Additional Windows Debug comparisons isolate one change at a time in the same compiler configuration. Each pair alternates which build runs first. The table shows the median of six per-run p95 values. These diagnostics ran alongside background compilation and do not estimate the refresh rate of a presented window.

| Isolated operation | Samples per run | Before (ms) | After (ms) |
| --- | ---: | ---: | ---: |
| Resize a column of 36 rows with two labels and a spacer | 320 | 4.75 | 3.92 |
| Record and visit 160 rows with 18 quads each, caching disabled | 48 | 8.18 | 5.75 |
| Visit the same nested drawing after warming the row caches | 48 | 4.34 | 0.11 |
| Scroll near row 9,500 of 10,000 rows, explicit heights | 120 | 5.31 | 0.40 |
| Same traversal, measured heights | 120 | 49.53 | 0.39 |

- Moving through 18 transparent modifiers required 19 child measurements for one proposal. Forwarding a validated measurement takes one. For a 24-row placement the number of submitted damage rectangles fell from 97 to one. The rendering tests compare packed and standalone pixels.
- With all 1,000 row heights set explicitly to zero the initial pass previously built 2,000 rows. Four repeated size and target queries on a 4,096-row list hashed IDs 16,392 times with explicit heights and 32,392 times after a measured layout. The regression allows fewer than 64 hashes. With a row height of 24.2 and spacing of 0.2, the old last target was 21.45 points past the computed content extent. The test allows a difference below 0.05 points.
- The 10,000-entity wide hierarchy exposed a Debug-only duplicate-child assertion with quadratic cost, in addition to the repeated child collection copies. A run before grouping parent writes took 35.58 s to prepare and 39.60 s to reload. Three subsequent diagnostic runs took 0.70–0.85 s and 0.39–0.57 s respectively. The warm run keeps the preview world and reloads the document.
- Preparing guides on a chain of 512 pending models took 424 ms in a single four-sample diagnostic and 4.58 ms with a per-pass ancestor map. The tests hide an ancestor, build the guides again, and check that descendants and cycles stay hidden.
- A Release baseline run on the populated Garden scene reopened the moved coordinate as `14.3000001907349` instead of `14.300000190734863`. The assertion compares the entire reopened scene to the committed model. The transform encoder now uses the decimal format and preserves neighboring entity blocks.

### Paint list, caption and resource lifetimes

The caption walk visited 64 body controls again after moving their parent only horizontally. It now reuses the established lower bound. Moving a child into the caption, or inserting one there, restores its hit region. The overflow tests also exercise a clipping scroll view.

The Windows Debug Vulkan comparison below used real render-world tessellation and packed uploads. Each row drew a rectangle and an ellipse. For each of six alternating pairs the harness discarded two passes, then timed 60 builds of 160 rows plus one window slice. It walked the resulting items and checked 9,982 nonempty slices over 62 passes. These are medians of the per-run percentiles in milliseconds. They include command recording and the update scheduler. They exclude presentation.

| Rows invalidated per build | Before p50 | After p50 | Before p95 | After p95 |
| --- | ---: | ---: | ---: | ---: |
| 0 | 1.31 | 1.04 | 1.80 | 1.45 |
| 16 | 1.79 | 1.46 | 2.82 | 2.11 |
| 160 | 4.62 | 4.54 | 6.46 | 6.51 |

The render item stride on this host fell from 1,160 to 208 bytes. The fully dirty case showed no material gain. Each pass of the benchmark suite also ran the geometry page lifetime and pixel comparisons. A separate test interleaves cached and fresh draws, repeats a layer, then mutates a copy of one item.

A progressive scene attachment used to keep the worker's previous collection of asset handles alive until the next attachment. That could force a copy of the dictionary on each insertion. A weak reference to a model pruned by the worker stayed alive in the regression. The installer now releases its snapshot before returning to the worker. The world still owns all referenced assets.

### Animation validation

On the same Windows host, four alternating optimized runs timed twelve iterations after warmup. The isolated program used the engine's animation sources and Math implementation and checked the number of keys and sampled pose each time. For a translation track with 80,000 keys the median p95 for whole-library validation changed from 99.98 to 13.06 ms. Validation plus compilation changed from 118.62 to 16.59 ms. These timings concern importing or replacing the full clip. Drag and commit timings are measured separately. The tests include blank and oversized IDs, duplicate keys near the end of a clip, and canonically equivalent spellings of a single target node.

### Text and geometry during a width change

The Windows Vulkan diagnostic used a 940 × 482 AdaUI text editor with 200 lines, two highlighting spans per line and 48 fully transparent rounded backgrounds. It recorded, tessellated and uploaded geometry for 64 iterations after eight warmups. The rendered glyph count remained 1,427. The internal representation went from 1,491 stored commands to 16. Expanding the runs produced 1,443 public commands. The 48 omitted commands were invisible fills. A regression changes the fill from clear to visible and verifies the updated path.

| Work per pass | Before p50 | After p50 | Before p95 | After p95 |
| --- | ---: | ---: | ---: | ---: |
| Prepare backgrounds | 0.182 | 0.090 | 0.212 | 0.107 |
| Record text | 0.999 | 0.520 | 1.243 | 0.619 |
| Tessellate and upload | 5.948 | 2.853 | 7.170 | 3.670 |
| Entire pass | 7.091 | 3.424 | 8.452 | 4.238 |

The values are milliseconds, measured with unoptimized modules and six alternating pairs. A second six-pair experiment reused paint within consecutive glyphs and batched quads from each atlas. The p95 of the entire pass fell from 4.275 to 3.342 ms. Its implementation was then split into overloads to keep per-glyph opacity intact. The regression checks every uploaded vertex against individually drawn glyphs across color, outline and font changes under a perspective transform. These timings end before presentation.

In another six pairs, updating the graphics context for 160 uncached rows of 18 rectangles reduced p95 from 8.49 to 3.20 ms. Clipping 288 rectangles took 4.02 and 0.72 ms respectively. The unrelated layout control in this comparison varied from 5.42 to 5.85 ms. A separate stack experiment reduced p95 for 320 width proposals to a 36-row column from 4.41 to 3.63 ms. The latter preceded the tests for changing a modifier's child and mounting a detached layout under a new owner.

Dragging a divider also caused four stationary controls to record their contents again. The Studio regression checks the project switcher, notification bell and both tool strips. After the drag, hovering the inspector changes only the appropriate strip's recording and shows the tooltip. Leaving it clears the tooltip.

### Linux model imports

The [workspace refresh test](../../.specify/bugs/linux-import-refresh/test.md) found a lost pipe notification, leaked descriptors and blocked cancellation during setup for model editing. In the full Ubuntu 24.04 editor build, repeated voxel import and drop succeeded after the reader fix. The Linux runner keeps streaming command output. The Windows runner is separate.

### Subscribed environments and [#323](https://github.com/AdaEngine/Ada/issues/323)

Run `ADA_PERFORMANCE_BENCHMARK=1 swift test -c release -Xswiftc -enable-testing --no-parallel --filter EnvironmentRebuildBenchmarks` in a shell with the engine toolchain. The [fixture](../../Tests/AdaUITests/EnvironmentRebuildBenchmarks.swift) mounts 96 project rows, collects 674 nodes and reads 576 subscriptions from those nodes. It changes a generation in between two independently constructed environments and checks the expected match count. A separate path applies 72 changing generations to the live tree and checks every descendant received the final one.

The Windows comparison replaced only `EnvironmentValues.swift` in an otherwise identical tree. The base file was checked against the Git blob at `ebb6bc12b`. Both versions used Swift 6.3.1 with `-O` and whole-module compilation for AdaUtils, AdaUI and the test harness, with the same remaining SwiftPM debug dependencies. These are medians of six alternating pairs of 64 measurements after eight warmups. Builds were also active. Each row is an independent operation on the tree. The four rows do not add up to frame time.

| Operation | Original p50, ms | Changed p50, ms | Original p95, ms | Changed p95, ms |
| --- | ---: | ---: | ---: | ---: |
| Compare the 576 subscriptions | 0.171 | 0.154 | 0.305 | 0.184 |
| Compare all stored values at 674 nodes | 5.230 | 0.633 | 7.652 | 1.022 |
| Compare while ignoring the view proxy | 5.200 | 0.513 | 7.439 | 0.758 |
| Propagate one update through the mounted tree | 2.980 | 1.615 | 4.322 | 2.250 |

The full improvement includes sharing a map when just the view proxy changes, avoiding map copies for ignored-key comparisons, recognizing identical assignments and retaining concrete equality information. A typed projection alone in an earlier six-pair experiment reduced subscription p95 from 0.340 to 0.075 ms and live propagation p95 from 3.607 to 3.178 ms. The latter experiment already included the earlier map comparison change on both sides. The version with a separate last assignment had lower propagation cost. Its subscription-only cost was higher than the fastest isolated strategy. The [regression](../../.specify/bugs/environment-subscription-copies/test.md) covers a false body invalidation and verifies that replacing a closure still updates the consumer.

## Windows Release observations before publication

The following observations were collected while iterating on individual fixes. They come from different intermediate builds. Background compilation was active during some runs. The final combination, including the environment changes, has no matched end-to-end rerun. No result here establishes parity with GPUI or a sustained 120 Hz across the editor.

### Visible movement

On the 144 Hz primary display at 150% scaling, the Windows probe sent mouse messages to a foreground Studio window with a 1918 × 1149 pixel client area. It sampled the visible edge during six seconds of motion and compared its final position with its starting position. The original text document with a collapsed project tree showed about 39, 40 and 49 distinct positions per second for the left, right and bottom handles. In a later instrumented build with the tree expanded the counts were 108, 120 and 132 per second. The three later runs had p95 intervals of 14.27, 14.10 and 13.85 ms with a zero-pixel endpoint error. The changed expansion state and instrumentation prevent a controlled speedup claim.

Two separate runs with Skeletal Garden showed about 5 positions per second on each side of the original scene and 34 and 40 in an intermediate build. Moving the playhead on the model timeline reached 87.5 positions per second in that build. Rendering animated content remains the most expensive case.

### Editing and loading

The following single-run figures use the Release Swift Testing harness on Windows. The harness mounts Studio content or loads a preview without presenting to the screen. The two data columns come from the original code and an intermediate version respectively.

| Workload | Original | Intermediate |
| --- | ---: | ---: |
| Mounted timeline, 60 seeks, p95 | 105.09 ms | 1.88 ms |
| Mounted timeline, longest seek | 111.84 ms | 1.91 ms |
| Unkeyed pose on an 80,000-key library, 60 updates, p95 | 977.76 ms | 0.19 ms |
| Model transform, 120 drag updates, p95 | 0.179 ms | 0.077 ms |
| Model transform, one release | 1,445 ms | 13.84 ms |
| First preview batch, cold editor cache | 2.348 s | 0.436 s |
| Preview ready, cold editor cache | 2.763 s | 0.830 s |
| Preview ready, warm editor cache | 1.134 s | 0.478 s |
| Longest warm main-actor heartbeat interval, nominal 20 ms | 175 ms | 34 ms |

The original model edit hit a numeric precision mismatch on reopening. Its timing was recorded before that assertion. The changed run preserved the edit. The original 256-track marquee measured 27.48 ms at p95 and 30.35 ms maximum. The original headless selection on the 10,000-entity wide scene took 5.55 ms at p95, dragging took 0.385 ms and releasing took 8.71 s. The corresponding installed scene took 9.98 s to release. Final matched runs for these cases, dense retiming, memory over multiple open/close cycles and foreground scene readiness remain outstanding.

### Coverage limits

Focused Windows and Linux test runs, the Windows Release build, SwiftLint and the documentation checks were run at different points in development. Three Linux tool-permission tests failed on the original and modified versions. Their fixture manifests list only macOS and Windows. The first complete Vulkan run had a thin-slat lighting mismatch. Two focused reruns passed. There was no final full rerun, independent review, macOS runtime pass or browser runtime pass before opening the pull request.
