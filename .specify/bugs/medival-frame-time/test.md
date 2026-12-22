# Metal Play frame stalls in Medival

- **Result**: verified

The held presentation previously timed out before the next bridge item
could execute. After the fix that item completes while the window still
refuses to return its busy texture. The 15 completion and queue tests
passed twice. The macOS window suite passed both real Metal tests,
including resize. The 11 overlay and native submission tests passed with
their GPU flags enabled in a separate process. Running them in the same
process as headless tests initially selected the headless renderer.

The isolated inspector tests passed (3 tests). With 3,756 numbered
entities and one actor replaced per refresh, the median of 32 refreshes
fell from 32.39 to 2.05 ms. Selection, removal, duplicate names and
agreement with a fresh inventory were checked. In Medival all 99 tests
passed using the new Release executable.

## Reproduction

Use macOS product Play in Release on Apple M3 Pro with Valley and
Glade Camera at 2048 × 1400. Wait for 25 completed frames. In a
24-second editor.play.run_scenario run press T at 0.5 s, release
at 1.2 s, and move to (512, 315) at 3 s. This starts the fixed siege
with seed 429. Capture the game at 6, 10, 14, 18 and 22 s and divide
each change in frameSequence by four seconds. Keep the same source
size and camera, and start fresh for each run. These figures compare
the complete game and engine changes together.

| Release run | Four intervals (FPS) | Median FPS |
| --- | --- | ---: |
| Original 1 | 10.75, 11.25, 13.50, 14.00 | 12.375 |
| Updated 1 | 17.75, 18.50, 20.75, 20.00 | 19.25 |
| Original 2 | 11.00, 12.00, 13.75, 13.50 | 12.75 |
| Updated 2 | 15.75, 16.50, 19.50, 18.50 | 17.50 |

The median over eight intervals per build rose from 12.75 to 18.50 FPS.
The GPU validation suite was running in the background during these runs.
All captures contained nonuniform frames and all runs had zero script
errors. Dynamic entity counts varied slightly with simulation timing.

Separate SAGA traces showed that the median submission gap between the
3D composite and the HUD fell from 24.75 to 0.42 ms. The main 3D GPU pass
still took 17.99 ms with a median 140 indexed draws and 15 render encoders.
The queue stall is resolved. The 60 FPS target remains open.

## Control run

With the independent GPU validation process paused for both runs and
tracing disabled, the original build produced 11.00, 11.75, 14.00 and
13.50 FPS (median 12.625). The updated build produced 17.75, 18.25,
20.50 and 19.50 FPS (median 18.875). The increase in the median was
49.5%. Both runs completed at 2048 × 1400 with zero script errors.
The only subsequent source edits to the compiled editor model were
line breaks to conform to SwiftLint.
