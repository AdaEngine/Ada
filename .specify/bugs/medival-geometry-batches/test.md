# Valley siege on M3 Pro

- **Result**: verified

Verification covers geometry submission, camera preparation and shadows.
The game remains below the 60 FPS target.

Product Play at 2048 × 1400, seed 429, T pressed at 0.5 s, released at
1.2 s, pointer moved at 3 s. Completed game frame sequence deltas over
four-second intervals starting at 6 s. Release measurements used the
same Studio build with the changed Swift modules recompiled and linked
and the WESL resource updated. Each listed run completed with no script
errors. Development runs with script errors were excluded.

| Build | Four consecutive intervals (FPS) | Median FPS |
| --- | --- | ---: |
| Previous Release (quiet control) | 17.75, 18.25, 20.50, 19.50 | 18.875 |
| Geometry, camera query and ordered command admission | 25.75, 26.25, 27.25, 27.00 | 26.625 |
| With directional PCF optimization | 27.25, 24.25, 31.75, 31.25 | 29.25 |
| With queued presentation and 32-batch limit | 35.25, 36.00, 36.50, 37.25 | 36.25 |

The median main 3D GPU interval fell from 19.90 ms to 13.25 ms with
the PCF change. Overlapping GPU intervals must not be summed. The 60 FPS
target remains open. Render resolution, scene assets, shadow quality
and effects were unchanged.

For the opt-in geometry test, capture stdout with both
`ADAENGINE_SAGA_TRACE_GROUPING=1` and `ADAENGINE_VIEWPORT_LATENCY_TRACE=1`.
Run `MEDIVAL_METAL_TRACE=/path/to/trace python3 -m unittest script.tests.test_medival_metal_trace`.
The original trace measured 15 render encoders per main pass and the
updated siege measured one. A Metal readback test also compared four
ordered draws in separate passes with one group. All four color targets
and depth matched exactly, including depth rejection and alpha blending.
The renderer retained the original resolution and all draw calls.

36 focused AdaEngine tests passed. Three GPU shadow tests passed for
continuous filtering, neighboring cascades and PCSS penumbra width.
The final SAGA Metal and presentation selection passed 532 tests.
