# Verification of the Metal ray query dependency pin

- **Date** 2026-12-10 to 2026-12-11
- **Assessment** [Metal ray query dependency pin](assessment.md)
- **Fix** [Pin the merged SAGA change](fix.md)
- **Result**: verified

| Check | Result | Evidence |
| --- | --- | --- |
| Real Metal traversal before the pin | Failed | The device supported render-stage ray tracing, AdaRender reported it unavailable, and the camera selected the software BVH. |
| Real Metal traversal after the pin | Passed | The same test selected `metal-ray-query` and confirmed the mean color error remained below 0.005 compared with the software BVH. |
| Hardware shader failure | Passed | The injected pipeline failure appeared in the log. The same scene fell back to the shader BVH, reported the failure reason, and matched the reference frame. |
| MetalFX and hardware traversal regressions | Passed | Six on-device tests passed, including spatial upscaling and independent camera histories. |
| Full macOS SwiftPM engine suite | Passed | Swift Testing reported 3,659 tests across 653 suites with no failures. Platform-gated tests retain their standard skip conditions. |
| Broad macOS GPU validation | Failed | The serial runner hit SIGBUS in the WGSL shader parser. The interrupted portion was resumed in separate processes. Across the two isolated batches, 63 GPU tests exited with SIGBUS. The original Dynamic GI crash also reproduced with the previous SAGA pin. |
| Editor | Failed | The run outside animation authoring completed with 177 issues. Individual animation authoring tests produced 67 passes and three SIGSEGV exits. |
| WebUI | Failed | 285 of 305 tests passed. The other 20 fail on the stale native agent contract snapshot and also failed on clean main. |
| Repository Python suite | Passed | 220 tests reported, including 18 prerequisite or platform skips. |
| SwiftLint and diff checks | Passed | The contributor runner passed content, SwiftLint, and diff checks. Its secret scanner flagged the public SAGA merge SHA as a high-entropy string. |

The focused runtime verification used the actual revision resolved from the public SAGA repository. Vulkan, browser, and physical iOS runtime behavior were outside the on-device verification.
