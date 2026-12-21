# Medival Window Play verification

M3 Pro, Release, sibling SAGA, native 2048 × 1400. Each scenario starts a
new player, presses T, moves the pointer at 3 s, and captures the Valley
siege at 6, 10, 14, 18 and 22 s. Each interval uses the difference in
published scene frame sequence divided by elapsed scenario time. All runs
below completed without script errors. Instruments was off.

| Studio with Metal HUD | Four successive 4 s intervals in FPS | Median FPS |
| --- | --- | ---: |
| Window Play before | 41.00, 42.00, 46.25, 45.00 | 43.500 |
| Window Play after, run 1 | 54.25, 55.50, 57.50, 56.25 | 55.875 |
| Window Play after, run 2 | 59.00, 59.00, 60.00, 61.25 | 59.500 |
| Medival project, previous Studio closed | 56.75, 57.50, 57.00, 60.50 | 57.250 |

Separate direct launches of the same player role measured time between
published scene textures in the steady part of the run. The detailed probe
adds overhead. The third row only logs viewport latency. These intervals
measure scene publication and do not claim physical display timing.

| Player | Intervals | Median ms | P95 ms | P99 ms |
| --- | ---: | ---: | ---: | ---: |
| Before with stall probe | 574 | 21.94 | 54.51 | 95.36 |
| After with stall probe | 941 | 16.62 | 26.96 | 36.57 |
| After with timestamps only | 956 | 17.11 | 26.13 | 33.15 |

The 16.67 ms budget is still exceeded in the tail. Stable 60 FPS remains open.

Set ADAENGINE_STALL_PROBE=1 and ADAENGINE_STALL_THRESHOLD_MS=0.16.
Set MEDIVAL_SCENE_STALL_LOG, MEDIVAL_GRAPH_STALL_LOG and MEDIVAL_TOOLBAR_LOG
to the captured player log for the opt-in Python regression tests.
The original runs failed on repeated source checks, graph encoding and
full toolbar rebuilds. The HUD test also reproduced a full scene rebuild
before the isolated label change. It checks recovery after a failed read.

68 focused AdaEngine tests passed, including both window queue limits.
Six GPU tests passed, including gathered PCF versus clamped taps, PCSS,
graph materials and G-buffer values. The SAGA suite passed 2074 tests
with complete strict concurrency checking and warnings as errors.
The full cross-platform contribution matrix was not verified locally.

## Instruments

Two 12 s Metal System Trace recordings attached to the Window Play child.
Filter the player PID over the common 1.2–11.4 s window. Calculate the union
of active GPU intervals between the first and last present requests and
divide by the number of present intervals. Channel time overlaps. The
instrumented runs are separate from the FPS table above. Instruments
reported a DWARF warning on harfbuzz.o in both captures. CPU attribution
in that library may be incomplete.

| Metric | Before | After |
| --- | ---: | ---: |
| Present intervals | 348 | 562 |
| Median request interval, ms | 22.83 | 17.33 |
| P95 request interval, ms | 53.66 | 31.59 |
| GPU active per interval, ms | 19.61 | 15.57 |
| Fragment active per interval, ms | 18.17 | 14.89 |
| P95 GPU gap among gaps above 1 ms | 12.58 ms | 4.85 ms |

Separate detailed engine probe runs measured SceneView update median
16.37 → 10.95 ms and main geometry encoding median 2.65 → 1.04 ms.
Only 32 source scans exceeded the 0.16 ms reporting threshold in 1023
updates, compared with 569 in 590 before. The earlier Studio remained
open in the initial tests and was closed for the final project run.
