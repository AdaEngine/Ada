# Material buffer churn during Playground frame stalls

- **Result**: in-contract
- **Reported**: 2026-12-07

## Reproduction

Run the local third-person fixture with the merged grid and directional shadows in Windows Chromium. Replay running, jumping, and orbiting for at least 90 seconds. Instrument the actual WebGPU buffer creation and bind group entry points. In one eight-second window ending at 64 seconds, the player averaged 27.4 canvas submissions per second. It created 222 new 656-byte uniform buffers and recorded 1,311 binding-15 references to newly created buffers. There were no such allocations in the preceding movement windows. The browser animation callback rate stayed near 60 Hz. The trace also shows a separate 624-byte buffer type and elevated submission latency.

## Root cause and remediation

`PBR3DUniforms` discards both its material-owner references and immutable, value-keyed GPU buffers after one extraction with no write for the material. An unchanged material returning after a skipped extraction has to reallocate and upload its constants. Retain the immutable buffers for a bounded number of extraction frames. Preserve material-owner eviction and current-frame binding validity. This addresses the PBR churn during the browser stall. The source of the initial stall remains under investigation.

## Scope and validation

- `Sources/AdaCorePipelines/CorePipelines/PBR3DUniforms.swift`
- `Tests/AdaEngineTests/MaterialUploadReuseTests.swift`
- Verify reuse after a gap, eviction after the retention window, owner lifetime and in-flight material mutation in the headless device suite. Repeat the browser capture with shadows.
