# WASM frame measurements

## Setup and procedure

Windows 10.0.26300, Ryzen 9 7900X, GeForce RTX 4070, driver 610.88, hardware WebGPU in headless Chrome 159.0.8154.113. The display is set to 144 Hz. All runs used a visible document, 1920 × 1080 backing canvas, DPR 1 and no explicit FPS cap. Swift 6.3.2 Release for WASI, SAGA 8d0e740e and Mado 336966f3. The application uses DefaultAppWindow and the unmodified browser scheduler. The benchmark changes no global quality or pacing settings.

Baseline engine `ab04a35c2` with the same Swift demo sources and manifest target as the candidate. The candidate adds the compact WebGPU sprite path. Identical control and sampling code in both exports. WASM SHA-256 digests of the measured builds follow.

- Baseline `8805639ac7cef3eb6e77992acfe319e86b6272ae8e7636e5eda7e70f9bf639e2`
- Candidate `bd1b5126e8b55ba630de70102a7f9c321f00ccd1064033b786d15908ec0c5e11`

Use the [guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Guides/WASMFramePerformance.md) for reproduction. Each workload used three pairs in AB, BA, AB order. Each fresh page completed at least 30 frames, then followed the automatic route for 5 seconds before recording 30 seconds. Presentation timestamps count the completed SAGA copy into the game canvas. Actual scanout depends on the compositor. Raw local data is under `.build-tools/comparison/`. No screenshots or CPU profiling during these runs.

## Medians

| Workload | FPS before | FPS after | Change | p95 ms before | p95 ms after | Change | Baseline FPS range | Baseline p95 range, ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Fireflies 10k | 121.39 | 137.10 | +12.9% | 11.26 | 9.88 | -12.3% | 14.93 | 0.39 |
| Fireflies 50k | 75.78 | 92.86 | +22.5% | 15.85 | 12.96 | -18.2% | 8.81 | 1.47 |
| Foundry 1,024 | 99.07 | 102.76 | +3.7% | 12.01 | 11.77 | -2.1% | 4.19 | 0.57 |
| Foundry 4,096 | 63.45 | 58.45 | -7.9% | 18.13 | 19.34 | +6.7% | 4.15 | 1.40 |

Both standard workloads reached their FPS and p95 goals. Fireflies gained 15.70 and 17.08 FPS at the two loads. These differences exceeded the corresponding baseline ranges, and p95 fell by over 10% at both loads. Each candidate run beat its paired baseline in 2D. In the standard 3D scene the difference was smaller than the baseline spread. These data do not establish a 3D speedup.

## Individual samples

Each row lists the three trials in chronological order for that build. Interval columns and callback rates are medians across the trials. The resource range covers the SAGA host's once-per-second samples. The stall count sums intervals longer than 50 ms.

| Workload | Version | FPS | p95 ms | Median ms | p99 ms | Stalls | rAF Hz | Live resources |
| --- | --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| Fireflies 10k | baseline | 121.39, 124.89, 109.97 | 11.26, 10.98, 11.37 | 7.65 | 12.29 | 0 | 140.96 | 73–74 |
| Fireflies 10k | candidate | 128.92, 137.10, 139.42 | 10.95, 9.88, 9.07 | 7.03 | 11.19 | 0 | 143.52 | 75–76 |
| Fireflies 50k | baseline | 83.02, 74.21, 75.78 | 14.74, 16.21, 15.85 | 13.32 | 17.57 | 0 | 141.90 | 74–74 |
| Fireflies 50k | candidate | 94.04, 92.86, 90.66 | 12.73, 12.96, 13.56 | 10.75 | 14.16 | 0 | 143.12 | 75–76 |
| Foundry 1,024 | baseline | 97.08, 99.07, 101.27 | 12.43, 12.01, 11.85 | 9.93 | 14.23 | 0 | 143.74 | 139–139 |
| Foundry 1,024 | candidate | 102.76, 102.76, 101.35 | 11.90, 11.58, 11.77 | 9.60 | 13.77 | 0 | 143.68 | 139–139 |
| Foundry 4,096 | baseline | 60.49, 63.45, 64.64 | 19.24, 18.13, 17.84 | 15.58 | 21.06 | 0 | 133.87 | 139–139 |
| Foundry 4,096 | candidate | 58.45, 56.87, 61.76 | 19.34, 20.06, 18.67 | 17.02 | 21.94 | 0 | 125.47 | 139–139 |

The 24 trials contained 67,280 completed frame intervals, including 0 longer than 50 ms. The largest absolute difference between elapsed sampling time and simulation time was 7.25 ms.

## Foundry stress repeat

The first set of three pairs showed a 7.9% drop in the 4,096-tile workload. The browser callback rate was also lower. A second independent set of pairs used the same route, resolution, workloads and binaries, with no background build. Local records are in `.build-tools/foundry-repeat/`.

| Version | FPS | p95 ms | Median FPS | Median p95 ms | Median rAF Hz |
| --- | --- | --- | ---: | ---: | ---: |
| Baseline | 64.97, 65.69, 60.45 | 17.94, 17.46, 20.06 | 64.97 | 17.94 | 136.75 |
| Candidate | 63.70, 62.84, 64.93 | 18.12, 18.56, 18.08 | 63.70 | 18.12 | 134.64 |

The repeated difference was -2.0% in FPS. This was within the baseline range of 5.24 FPS. No 3D improvement is claimed.

## Where the frame goes

Separate diagnostic sessions sampled the CPU and intercepted the SAGA host and WebGPU calls for about 4.2 seconds per workload. The table shows wall time from the Swift clock read to the workload record (mean per completion), record to first submit packet (median), bytes sent to the browser host per completion and time awaiting the canvas copy (mean). The submit interval includes preparation and transport setup. Work can overlap and the intervals cannot be added to reconstruct a frame. Diagnostic sessions had profiler overhead and different background load, so only the uninstrumented pairs determine the speed comparison.

| Workload | Motion ms before / after | Preparation to submit ms | Transport MB | Presentation wait ms |
| --- | ---: | ---: | ---: | ---: |
| Fireflies 10k | 1.82 / 1.63 | 1.53 / 1.51 | 0.962 / 0.322 | 4.35 / 4.65 |
| Fireflies 50k | 3.74 / 4.19 | 1.18 / 2.03 | 4.802 / 1.602 | 2.93 / 5.59 |
| Foundry 1,024 | 0.18 / 0.17 | 4.12 / 4.28 | 0.423 / 0.423 | 5.36 / 5.62 |
| Foundry 4,096 | 0.59 / 0.54 | 5.45 / 5.86 | 1.602 / 1.602 | 6.80 / 7.09 |

The physical change is a reduction in upload bytes. The general layout repeated a 3D affine basis, layer and UV endpoints for every axis-aligned sprite. Each group now shares four corners including depth and UVs (80 bytes per group). Its 32-byte instance uses four floats for center and size and four for color. The two 5,000- or 25,000-instance indexed draws still occur in order. Other sprite layouts retain the affine path. The browser regression test observed the old 960,000-byte upload at 10k and passed with the 320,000-byte bound after the change. The larger scene saves 3,199,840 bytes per frame including both corner records.

The 3D profiles show separate color and shadow draws with 1,024 or 4,096 instances each. Visibility preparation, dictionary operations and GPU completion waits remain costs at high density. The sprite change leaves the mesh upload size and draws unchanged. The earlier Zerg Rush pilot uses a different binary and is excluded.

## Final build check

After the paired runs, the compact path was hardened to skip empty or filtered groups before reading texture coordinates. The HUD now suspends timing on surface removal, observes failures before presentation and counts browser callbacks only during measurements. The final WASM SHA-256 is `e77280afd1a43f2672b109a8c75ef0574b081409e302999c93284c87a9355c39`.

Each workload was run again on the final export with the same warmup, duration and resolution. These individual checks are in `.build-tools/confirmed/`. They confirm the standard targets on this machine. Only the earlier paired runs estimate the effect of the optimization.

| Workload | Completed intervals | FPS | p95 ms | Intervals over 50 ms |
| --- | ---: | ---: | ---: | ---: |
| Fireflies 10k | 4,245 | 141.49 | 8.72 | 0 |
| Fireflies 50k | 2,761 | 92.02 | 13.56 | 0 |
| Foundry 1,024 | 3,222 | 107.37 | 11.41 | 0 |
| Foundry 4,096 | 2,060 | 68.64 | 17.56 | 0 |

## Correctness

- The final export and the baseline followed a 2.5 → 3.25 → 4.5 → 2.5 second sequence on the automatic route for each load. At full resolution the first three frames had distinct hashes, the last returned to the first hash and both versions produced identical sequences. The downscaled comparison at 2.5 seconds had zero mean error and zero bad pixels. Captures and results are in `.build-tools/verification/`.
- Seven pointer changes per scene and build took a median of one completion to appear in GPU readback. A click changed the image. Changing load, resetting and hiding the HUD worked on both builds. Input latency here excludes the compositor and the display.
- At explicit 30 and 60 FPS the measured rates were 29.96 and 60.00. Resize and simulated visibility changes invalidated recording. The headless browser kept reporting visible when minimized. The test dispatched a visibility event, checked for a stopped clock, and separately verified actual canvas removal, zero additional presentations and no simulation time advance while detached and resumption after reattachment.
- The AdaWebPlayer SAGA smoke passed the existing browser golden and Mado lifecycle checks (mean error 0.459, 1.41% bad pixels). A disposable copy of the same scene loaded a camera movement system in AdaScript. Focusing the canvas and holding D moved the camera. The unmodified Medieval Arena compiler fixture lacks its runtime tile images and could not be used for this check.

## Validation limits

The native validation worker in Ubuntu WSL reported Vulkan on llvmpipe only. The stock `script/validate_gpu.sh` could not compile LinuxGamepad.c because the glibc declarations for clock_gettime, readlink and the open flags were missing. Re-running the same generated validation package and filter with `-Xcc -D_DEFAULT_SOURCE` built successfully. Its 502-test run failed with 200 issues including 3D golden differences and a GPU completion timeout followed by device-loss errors. No reference images were changed. The in-browser results are separate from native GPU validation.

A fresh filtered run on the same worker passed both SAGA sprite layout/picking and tile-occlusion smoke tests, along with the applicable WESL and WGSL checks. Swift Testing reported 15 tests across six suites. Three gated tests were skipped (weslSpritePixels, importedCanvasPixels, headlessLoadsTheBuiltinCanvasMaterialFromWESL). The full native GPU check remains unresolved. To isolate one failure, the auto-exposure case was run with the baseline and candidate sprite sources on the same worker. Both versions differed from the references at 4,062 and 2,848 pixels respectively for the two frames. The baseline and candidate outputs matched byte for byte for both of these frames. This does not explain the other failures.

The matching rendered states include real GPU readbacks and the artificial clock used for snapshots only. No timing report used a fixed clock. At 390 × 844 Chromium emulation both game canvases and controls fit. A real mobile GPU was not tested. With WebGPU removed the export displayed an actionable error. Local logs and captures stay in the task scratch directories.

## Orbital Foundry follow-up · 2026-12-28

The previous final export (WASM `e77280afd1a43f2672b109a8c75ef0574b081409e302999c93284c87a9355c39`) is the baseline for this comparison. The new WASM is `cb74297b89ed1246f0e24bb25b8d77091e14b1876a4385df337b0b82aa663a78`. The two exports have identical demo sources, JavaScript, shader assets, render scale, lighting, pacing and camera path. The earlier comparison above measures a different engine change.

### Where CPU time went

In separate 5.1-second profiling sessions, Chrome sampled JavaScript and WASM stacks at a requested 600 µs interval. The first run collected 4,671 samples, the second 4,838. The following percentages are inclusive shares of sampled stacks. They are sensitive to profiling overhead and do not add up to frame time.

| 4,096 tiles | Before | After |
| --- | ---: | ---: |
| VisibleMesh3DLists.prepare | 35.15% | 26.66% |
| Model3DExtractionCache.extract | 5.65% | 1.69% |
| Swift scene update | 2.59% | 3.84% |
| Median scene record to first submit packet | 4.69 ms | 3.20 ms |
| Median presentation packet to completed copy | 7.74 ms | 4.16 ms |
| Bytes sent to SAGA per completed frame | 1,602,312 | 1,602,312 |

The largest CPU cost was rebuilding the same part and material choices for thousands of copies of one mesh in both color and shadow passes. Within a pass and source, successive surviving placements at the same LOD now reuse the first placement's part records. Culling, fade, tint, transforms and shadow digest inputs are still per placement. The shadow pass skips unused previous transforms. When ordered IDs and colors are unchanged, extraction shares the previous array for motion history. The fallback keeps the existing ID lookup for reordered, inserted, recolored and duplicate placements. Neither the shader nor the GPU queue changed. Presentation waits include queued work, browser scheduling and synchronization. This probe cannot separate GPU execution time from those waits.

### Repeated comparison

The same PC, hardware browser, 1920 × 1080 settings and AB, BA, AB method above were used with 5 seconds of warmup and 30 seconds of recording per page. The two 3D workloads were rerun without CPU profiling or screenshots. FPS counts completed SAGA canvas copies. Each group reports medians of the three runs, and the final column sums stalls longer than 50 ms.

| Tiles | Build | Individual FPS | FPS | Median ms | Individual p95 ms | p95 ms | p99 ms | rAF Hz | Stalls |
| --- | --- | --- | ---: | ---: | --- | ---: | ---: | ---: | ---: |
| 4096 | baseline | 71.96, 70.07, 72.54 | 71.96 | 13.91 | 15.74, 16.30, 20.71 | 16.30 | 18.36 | 143.47 | 0 |
| 4096 | candidate | 92.84, 97.72, 90.48 | 92.84 | 10.72 | 12.89, 12.31, 13.85 | 12.89 | 14.68 | 143.93 | 0 |
| 1024 | baseline | 110.47, 112.19, 113.82 | 112.19 | 8.67 | 11.85, 11.22, 10.83 | 11.22 | 13.07 | 142.95 | 0 |
| 1024 | candidate | 139.90, 124.19, 121.00 | 124.19 | 7.70 | 8.90, 10.86, 10.78 | 10.78 | 13.30 | 143.70 | 0 |

At 4,096 tiles, median FPS rose 29.0% and p95 fell 20.9%. The gain of 20.88 FPS exceeded the 2.47 FPS baseline range. All three pairs improved. The p95 change alone was smaller than its baseline spread. At 1,024 tiles, median FPS rose 10.7% and p95 fell 3.9%. The baseline FPS range at that load was 3.35 FPS. Across all twelve runs the sampled live resource count stayed at 139. No interval exceeded 50 ms.

Chrome recorded two 36-index draws of 4,096 instances per frame in both profiles (532 draws over 266 completions and 834 over 417). Full-resolution hashes matched at 2.5, 3.25, 4.5 and 2.5 seconds in both scenes at both loads. Input latency stayed at one completed frame by median. The browser verification also checked resize, simulated visibility change, actual canvas detachment and resumption, click, load, reset, HUD and explicit caps (29.94 and 59.99 FPS). The uninstrumented timing reports and images are in `.build-tools/orbit-comparison/`, `.build-tools/orbit-standard/` and `.build-tools/orbit-verification/`. See the [replay guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Guides/WASMFramePerformance.md) for commands.

The Windows regression test initially failed because history did not share the input storage. It passed after the change, along with checks for recoloring, repeated IDs, reordering and removal. The grouped placement test compares the actual per-instance data, draw ranges and triangle counts against submitting one placement per source. It passed on Windows and Linux. The generated mesh assigns both parts material index 0. A separate Linux test fixture explicitly assigned index 1 to the second part and observed four single-instance blended draws in the camera pass and none in the shadow pass. Both passes still matched the separate submissions.

For a new comparison, use the saved `.build-tools/orbit-before/` for the older version. The interactive preview on port 8787 now serves the optimized build.
