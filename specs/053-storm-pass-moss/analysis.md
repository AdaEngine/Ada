# Coverage

- **Result**: ready

| ID | Category | Severity | Location | Resolution |
|---|---|---|---|---|
| A1 | Camera | Advisory | spec.md FR-001, FR-004 and plan.md paragraph 1 | The filmed eye is below the free camera floor. T001 uses a separate raised view and tests reset. |
| A2 | Cost | Advisory | spec.md SC-003 and plan.md paragraph 2 | T002 bounds the dense local draw. T005 measures the entire film including both segments. |

FR-001 maps to T001 and T003. FR-002 and FR-003 map to T002 and T003. FR-004 maps to T001 and T004. SC-001 uses captures and playback in T003, SC-002 uses T001, T002 and T004. SC-003 uses T005. T004 covers both guide locations. No design conflicts were found.

## Validation and remaining gaps

- SC-001 and SC-002. Inspection caught open edges on low-detail gravel in the puddle. The live patch now replaces coarse stones and grass inside the same bounds. A regression test reproduces the problem before the fix. All 30 showcase tests passed. Twelve direct captures match their movie frames before encoding. The eight sampled views outside the close shot stayed identical across the gravel fix. Flight was exercised with preset 4, pause, strafe and reset on Windows.
- SC-003. The native RTX 4070 full-minute medians across three runs after warmup are 209.88 FPS at 1440p and 138.52 FPS at 4K. These are 0.70% and 0.73% below Braid. Both segment targets held. Local evidence under `.build-tools/storm-pass` includes `Moss-FPS.md`, `Moss-Check.txt`, `moss-final.log` and `moss-enginebench.log`. The five engine benchmarks passed. Other platforms and GPUs were not measured.
- The full SAGA GPU run on Windows Swift 6.3.1 reached a 25-minute cutoff. A focused rerun passed the shader and sprite checks and repeated the existing temporal lighting failure at Render3DScreenProbeTemporalTests.swift line 203 (0.88450944 against 0.9). See `moss-gpu.log`, `moss-gpu-focused.log` and the earlier `gpu-repeat.log`. Full GPU validation remains open. Swift 6.3.2 was unavailable.
