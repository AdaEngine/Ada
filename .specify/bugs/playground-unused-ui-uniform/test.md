# Playground browser verification

The final WebAssembly player built with Swift 6.3.2 and passed the focused
browser regression. The unchanged assertion observed 25 unused projections
on the original player and passed on the final player. The Ada contribution
runner recorded Red, Green, and the post-change repeat. The independent 2D
playthrough found an actual draw binding in all 120 sampled orthographic
buffers. Screenshots captured live 2D and 3D canvas rendering. The source
lint and whitespace checks passed. The full native and platform suites have
not been run.

## Playback cadence

Chrome captured canvas submissions at 1191 × 627 under varying host load.
These are submission rates, not a display scanout measurement. The combined
walking and pointer orbit sample lasted roughly 12 seconds.

| Scene and build | Walk FPS | Orbit FPS | Combined FPS | Combined p95 |
| --- | ---: | ---: | ---: | ---: |
| Standard, before | 55.5 | 54.0 | 49.4 | 42.4 ms |
| Standard, final | 49.0 | 45.5 | 42.3 | 34.1 ms |
| Local simplified copy, before | 42.3 | 45.2 | 48.0 | 33.6 ms |
| Local simplified copy, final | 56.9 | 56.0 | 52.7 | 33.0 ms |

These sequential runs do not establish an overall FPS improvement from the
code changes. A prior run of the simplified copy already reached 58.3 FPS
in a shorter orbit sample. The final player removes the unused uploads, but
does not sustain 60 FPS. The local playtest is a separate project with the
floor markings merged and directional shadows disabled.

The raw captures are `motion-combined-*.json` in
`.build-tools/playground-starter-preview/`. The final browser tab was opened
in Play after the local player binary was verified against the export.
