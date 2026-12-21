# Window Play encoder checks on M3 Pro

The Release player used a copy of the Medival workspace, the Valley siege and the same output size (2048 × 1400). Trigger T and measure published scene frames in four consecutive four-second windows starting six seconds into each run. These figures are medians of four rates, not display refresh measurements. Each row represents a single run with zero script errors. A native control with a script error was excluded and repeated. The diagnostic camera overrides are confined to temporary builds.

| Configuration | HUD | FPS | Main encoders | Shadow encoders | Motion encoders |
| --- | --- | ---: | ---: | ---: | ---: |
| Native control | off | 60.125 | 1 | 8 | — |
| Shadow batching | off | 64.25 | 1 | 1 | — |
| Native control | on | 58.5 | 1 | 8 | — |
| Native after | on | 63 | 1 | 1 | — |
| MetalFX Temporal 1536 × 1050 before | on | 18 | 149 | 8 | 148 |
| MetalFX Temporal 1536 × 1050 after | on | 39.125 | 1 | 1 | 1 |

Trace tests match submission IDs from ADA-SAGA and SAGA-ENC. Enable ADAENGINE_SAGA_TRACE_GROUPING=1 in a Release build with the companion local SAGA. Set MEDIVAL_SHADOW_TRACE to the native siege log and MEDIVAL_TEMPORAL_TRACE to a siege log with temporal reconstruction enabled on the 3D camera. Run python3 -m unittest script.tests.test_medival_shadow_encoders script.tests.test_medival_temporal_encoders. These tests require at least 100 populated passes and compare median counts for render encoders, validation encoders and ungrouped indexed draws. Both failed on the original logs and passed on the updated logs.

With native rendering and HUD, the 95th percentile of intervals between published frames improved from 27.88 to 22.21 ms. GPU activity measured as the union of command intervals per update was 14.14 ms. Median SceneView update was 10.98 ms. These intervals overlap. Neither fits the 8.33 ms budget. Native camera resolution, graph masks and transparent order remain unchanged.
