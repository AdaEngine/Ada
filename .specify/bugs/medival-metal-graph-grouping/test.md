# Medival Retina siege verification

- **Result**: verified

Tested the Valley siege started with `T` (seed 429) on an Apple M3 Pro
on AC power. Both Ada Studio Release builds used product play, the same
Glade Camera transform, and a 2048 × 1400 game surface at native scale.
Each run measured completed GPU frames in four four-second windows,
starting six seconds into the input scenario. The two builds were
alternated, with one benchmark Studio instance running at a time.

| Run | Frame rates in FPS | Median FPS |
| --- | --- | ---: |
| Before A | 14.00, 12.50, 15.50, 15.25 | 14.625 |
| After A | 15.25, 14.50, 17.25, 16.75 | 16.00 |
| Before B | 13.50, 12.25, 15.50, 14.50 | 14.00 |
| After B | 15.25, 13.75, 17.25, 16.75 | 16.00 |

Across the eight intervals per build, the median rose from 14.25 FPS to
16.00 FPS (12.3%). Capture metadata confirmed the Retina dimensions and
reported zero script errors in all four runs. The game thumbnails at six
seconds showed consistent geometry and shading, with normal animation
variation.

A separate SAGA trace compared submissions with 212 indexed draws. Metal
render encoder count dropped from 120 to 45, and index-validation compute
encoder count likewise dropped from 120 to 45. Median CPU encoding time
for those submissions fell from 3.84 ms to 3.00 ms.

After the SwiftLint formatting adjustment, the Release build succeeded.
An additional run at 2048 × 1400 completed with zero script errors and a
median of 16.25 FPS. This run is outside the paired comparison above.
