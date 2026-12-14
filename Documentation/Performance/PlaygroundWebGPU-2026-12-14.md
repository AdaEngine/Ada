# Playground WebGPU frame pacing

Measured on 14 December 2026 in local Chromium on macOS with WebGPU over Metal.

**Check which Player the full editor loads before changing the renderer.** In the Air Mail scene, the parent page ran at 59.88 animation callbacks per second while Play completed only 11.12 frames per second. A diagnostic change to the older host raised Play to 51.03 FPS. Its slowest full second still contained only 32 frames. The 60 FPS target remains open.

## Full Playground experiment

Both runs used the same 29 November Player, scene, input schedule and 2702 × 1494 render target. A browser request override changed the wait after the last flush in the host's `submit` function. The override kept that wait for readbacks and when there was no presentation context. Explicit barriers and the final wait for presentation remained in place.

| Mode | Intermediate wait | Active seconds | Completed frames | FPS | P50 ms | P95 ms | P99 ms | Worst full second, frames |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Edit | Original | 8.200 | 174 | 21.22 | 44.8 | 90.0 | 105.6 | 17 |
| Edit | Diagnostic | 8.200 | 491 | 59.88 | 16.8 | 18.2 | 19.3 | 59 |
| Play | Original | 13.849 | 154 | 11.12 | 92.2 | 164.5 | 172.9 | 7 |
| Play | Diagnostic | 13.699 | 699 | 51.03 | 17.1 | 33.2 | 34.4 | 32 |

The measured mean time from entry to reply for opcode 6 (submit) fell from 1.86 ms across 4,306 calls to 0.46 ms across 8,573 calls in Play. These counts cover the full capture including restarts. Calls can overlap and include host work, so their durations cannot establish GPU utilization. The experiment implicates queue synchronization in this build. It does not establish a safe resource lifetime or isolate the remaining stalls.

## Separate Player comparison

The 30 November JavaScript host matched the Git blob `46fc70822ec61c824877fc8dba495eb983100653` from the [pinned SAGA revision](https://github.com/AdaEngine/SAGA/blob/0ec1175bc95feedeb6e77d1b02e94baf4545ae0f/web/webgpu.mjs#L1070-L1085). The exact revision of the corresponding WASM binary was unverified. These runs used the Studio preview protocol without the editor panels. They cannot establish performance in the full editor.

| Scene in Play | Render target | FPS | P95 ms | P99 ms | Worst full second, frames |
| --- | --- | ---: | ---: | ---: | ---: |
| Air Mail | 2702 × 1494 | 51.13 | 33.5 | 34.4 | 45 |
| Air Mail, repeat | 2702 × 1494 | 42.58 | 34.4 | 48.4 | 39 |
| Air Mail | 960 × 540 | 56.09 | 25.7 | 36.8 | 42 |
| Meadow | 2702 × 1494 | 40.29 | 38.6 | 133.3 | 9 |

The spread between identical-size runs warrants repeated measurements. Even at 960 × 540, Play exceeded the 16.67 ms frame budget at P95.

## How to measure

1. Build the WebUI and Player from one checkout and record the engine commit, SAGA pin and hashes of the actual JS and WASM responses. Check for stale browser caches. Record the browser version, GPU, refresh rate, device scale and actual texture dimensions.
2. Open the [web editor](../../Editor/Documentation/StudioWeb.md) in a foreground tab. Warm up the scene. Record stationary Edit, camera motion and Play separately. Replay the same input schedule for each variant. In the full-editor runs, the harness held Space for 75 ms every 657 ms, pressed R after game over and resumed input 240 ms later. The Play capture window was 15 seconds. Keep assets, effects and render size fixed. If the original test scenes are unavailable, label the replacement baseline separately.
3. Timestamp each increment of SAGA's `presentedFrames` inside the Player after the presentation fence resolves. Record the parent's `requestAnimationFrame` rate separately. The former tracks host-observed completion, while physical scanout remains unmeasured.
4. Calculate Play FPS as completed frames divided by active flight time. Exclude warmup and gaps between rounds. Compute adjacent intervals inside each active span. The original percentile calculation also includes an edge gap above 33.34 ms or the full span if empty. Sort intervals and select index `floor((n - 1) * q)`. Count frames in complete, non-overlapping one-second windows starting at each span's beginning.

## Next investigation

- Trace both [Swift transport overloads](../../Sources/AdaRender/Backends/SAGA/JSBrowserTransport.swift#L15-L26). Count calls that pass the early `onSubmitted` callback. For each SAGA packet record the reason it can or cannot enter the grouped path. The pinned host excludes empty packets, reads and immediate texture writes.
- Measure [grouped completion](https://github.com/AdaEngine/SAGA/blob/0ec1175bc95feedeb6e77d1b02e94baf4545ae0f/web/webgpu.mjs#L1314-L1333). Record actual group sizes, in-flight packet count, timer flushes and groups covered by the [presentation fence](https://github.com/AdaEngine/SAGA/blob/0ec1175bc95feedeb6e77d1b02e94baf4545ae0f/web/webgpu.mjs#L1727-L1735). The host groups up to eight packets and withholds early notification at 16 in flight.
- Correlate slow frames with WASM update time, JS encoding, queue waits and presentation. Compare a fresh full-editor baseline against one change at a time. If rebuilding restores grouping, investigate artifact selection before changing SAGA.
- Preserve the distinction between submission and completion. Keep staging buffers and referenced resources alive until GPU completion, including validation failure paths. Exercise readback, texture writes, resource reuse, scene switches, repeated restarts and device errors. Never ship the diagnostic override as a fix.

For the next comparison, collect at least three minutes of active Play per scene in the full editor, with repeated runs at the original resolution. Report per-second FPS, median, P95, P99, frames over 25 and 50 ms, worst stalls and input-to-first-changed-frame latency. Include any visible artifacts or WebGPU errors. A high average alone cannot demonstrate stable 60 FPS.
