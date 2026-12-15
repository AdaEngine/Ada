# Frame-time regression checks

The original nearest-prefix test failed on equal-distance candidates. After the change, all 62 selected tests passed on Windows in the surface cache and distance field suites, including the sparse and dense placement comparison. The opt-in CPU budget is measured in Release only. The material feature test first failed on ordinary and layered atmosphere materials and then passed with the other 9 material constants tests.

Local Windows Vulkan measurements use a private daylight courtyard scene on a GeForce RTX 4070, a 1920 × 1080 game surface, CORTAO, PCSS and SSR. Per-phase CPU instrumentation over 4,146 steady frames measured a median of 9.899 ms in the GI render node. After the scheduler changes the median over 2,360 frames was 1.199 ms. Sparse assignment fell from 1.768 ms to 0.088 ms. GPU timestamp sampling showed a reduction in the main pass from approximately 12.2 ms to 9.0 ms in the raster-depth experiment. These timings are diagnostic and do not establish presentation throughput.

PresentMon measures the actual output swapchains separately. Opting out of SOLYARA also requires disabling its SSGI fallback for the control. Never infer display FPS from UI ticks or from offscreen render submissions.

The SceneView regression test failed for all three queue capacities before the change. All seven SceneView tests passed after the change. The distance-field allocation regression first observed full volumes in an empty channel. All 63 field and cache tests then passed. The Windows release benchmark originally reported 299,613,932 bytes at 1080p.

With the optional channel the same benchmark reported 266,059,504 bytes. Four release Vulkan tests covering non-occluding light sources passed. A later scene-view regression check showed the shader clock lost time on skipped frames. The extractor now advances that clock at its normal synchronization boundary. The combined Windows test run reported 124 tests across 11 suites with no failures, including the late channel allocation and material time checks. Platform-gated GPU tests were skipped in that debug run.

With the test build, the game in the foreground, the editor visible, and the original source material culling restored, a 26-second orbit displayed 72.30 FPS with dynamic GI and 112.55 FPS with both indirect-light methods off. The game's own counter measured 71.88 and 112.30 FPS respectively. The 95th percentile display intervals on the 144 Hz desktop were 20.84 and 13.91 ms. This result includes local Vulkan backend changes. When the editor is foreground and both viewports render, the two surfaces compete for GPU time and these numbers do not apply.

Before the parallel broad phase, four repeated runs with 401 near and 100,000 far sources measured 0.504, 0.464, 0.523 and 0.546 ms against a budget of 0.5 ms. The same Release harness measured 0.293, 0.268 and 0.411 ms after partitioning. The benchmark executable used the SwiftPM Release object files and a selected test runner because building the full Release test bundle hit a Swift optimizer failure in the locomotion tests.

A longer 52-second orbit with both windows visible and the game in focus measured 71.26 displayed FPS, with a minimum of 58 in a sliding second. Without GI and SSGI it measured 107.98 FPS and a minimum of 92. A separate control run also rendered the editor surface, despite foreground game focus, and measured 42.91 and 31.43 FPS on the two swapchains. The game camera remained at 1920 x 1080. The remaining drops below 60 require further investigation.

## Guided probes and contact shadows

In a 105-second trial the parallel guide and projection reached 72.80 displayed FPS, with a 56 FPS minimum. The candidate spatial filter, surface-specific retirement and third FIFO image were not adopted. After adding the static vertex and contact optimizations, a 105-second trial with the CPU stall probe enabled reached 77.14 FPS, with a 63 FPS minimum. The trace includes an isolated 111 ms display interval.

All 28 Vulkan screen-probe tests passed with the parallel allocation and projection, including the comparison against unguided noise. A second run of ten selected GPU tests after shader cleanup and the vertex and shadow changes passed, including skinned pose, PCSS filtering, contact shadows, probe noise and field coverage. These were serial Windows Swift Testing runs of the debug test bundle with the opt-in GPU flag enabled. A separate CPU comparison of allocation indices, owners and ray counts after weighting matched the old ordering on 10,065 inputs.

The installed build with the four shader resources updated displayed 71.09 FPS at 1080p on a foreground 110-second orbit. All 7,741 sliding one-second intervals reached at least 63 frames. GPU busy time averaged 12.808 ms (95th percentile 14.929 ms). The display still exceeded 16.67 ms on 906 of 7,813 intervals, with a maximum of 69.499 ms. With dynamic lighting and the SSGI fallback disabled in a separate project, the same executable displayed 93.62 FPS with an 86 FPS minimum and 9.204 ms mean GPU busy time. The previous installed runs averaged 71.80 and 112.42 FPS with minimums of 59 and 101 respectively. The latest minimum with GI improved, while average FPS varied across runs.

These results apply to the game in focus. With the editor in focus the two surfaces still compete. The game swapchain measured 16.38 FPS with the stall probe and 25.92 FPS in the control without GI. Instrumented Vulkan acquisition and presentation calls typically took less than 0.1 ms, and a separate per-surface copy gate did not improve this case.

## Original reproduction

- **Result**: verified

The original 8.7, 9.0 and 9.2 FPS night viewpoints were retested at 1920 x 1080 with the game in the foreground on the same RTX 4070. PresentMon measured 72.13, 82.20 and 80.03 FPS with minimum rolling seconds of 67, 75 and 71. This verifies recovery in the original views. The moving-camera and dual-window limitations above remain separate from this check. Refactor validation reported 124 tests across 11 suites without failures. The parallel culling test compares padded source arrays with two copies of the reference survivors including instance order.

## AdaUI window textures

A behavioral Red run reproduced three identity failures in GlassBackgroundCaptureTests. The Green and Refactor commands passed 15 tests across the capture, geometry buffer and glass tab bar suites. On a continuous 20-second interval with two windows, instrumentation logged 469 allocations each for 1536 by 1050 and 1920 by 1140 BGRA8 textures before the fix and none after. See GlassAllocations.json in the private profiling folder. These logs measure allocation traffic only.

The release executable with SHA-256 05365475DEAA323006A01ECFA86A4D256E9294F9812F3ADAFB07A92EFCA73EC6 was tested in staging and installed locally. The glass-on-game and glass-off-game 105-second runs had 77.14 and 94.29 displayed FPS with minima of 66 and 87. The paired 30-second glass-on-edit and glass-off-edit traces showed 20.80 and 34.67 FPS on the same game swapchains when the editor took focus. Foreground GI still had a 62.55 ms longest display interval. These timings do not establish parity with uncapped Unity or isolate the FPS contribution of allocation reuse.

Focused SceneView tests covered reuse, invalidation and capture. The staged Windows check used two separate process identifiers. Selecting ApartmentDoor_Orange (entity 17) in the game displayed that entity and its components in the editor. A script override remapped an input from the cat to the sky. A rejected update retained the sky view, then restoring the original source restored the cat. The parallel session check used distinct MCP ports and confirmed that stopping and restarting one player during capture did not interrupt the other. See spec 034 for the Windows execution model.
