# Browser frame pacing verification

The paired Swift 6.3.2 WASM export ran the original 3D starter in Chrome at a
1191 × 627 backing resolution. The browser test drove held movement keys and
camera orbit and measured main-world updates separately from submissions to
the canvas.

| Browser build | Main-world updates/s | Walk canvas submissions/s | Orbit canvas submissions/s | Walk p95 interval | Orbit p95 interval |
| --- | ---: | ---: | ---: | ---: | ---: |
| Baseline | 126.3 | 10.9 | 11.7 | 120 ms | 141 ms |
| Fixed | 60.1 | 38.5 | 38.7 | 47 ms | 45 ms |
| Fixed with the baseline browser scripts | 60.1 | 40.9 | 34.3 | 46 ms | 61 ms |

The regression assertion failed against the old WASM and passed against the
fixed WASM. The readings are from local replays with other work running on the
host, so the exact speedup can vary. Canvas submissions do not establish the
physical display rate. The fix brings simulation to its configured cadence.
It does not guarantee 60 rendered frames per second.

The independent review also compiled the timing method in a scratch executable
with a stub for resource lookup. It covered rounded timestamps on 60, 120,
144 and 240 Hz schedules, a long stall, a rate change, invalid timestamps and
resource removal. SwiftLint and scoped contribution checks passed. The full
task gate was blocked by changes outside this task in the shared working copy.

After installing the fixed WASM in the loopback Playground, the original
project opened in Play with its mannequin, floor grid and directional shadow
rendered in the in-app browser. The previous WASM is retained in the local
build scratch area for comparison. Raw browser test output is saved in
`motion-pacing-red.log`, `motion-pacing-green.log`, and `motion-pacing-paired-green.log` under
`.build-tools/playground-starter-preview/`.
