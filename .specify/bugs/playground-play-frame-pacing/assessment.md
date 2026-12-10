# Playground Play frame pacing during movement

- **Result**: in-contract
- **Reported** 2026-12-06

## Expected behavior

Moving the character on the starter ground should preserve responsive movement and camera tracking. Character movement should not cause a sustained drop in rendered frame cadence compared with idle in the same scene. User-reported low FPS may also refer to the rate at which a browser surface presents frames.

## Reproduction and observations

Create the bundled 3D starter, choose Run, focus the scene, and compare several seconds at rest with sustained movement using the same view settings. The measurements count animation-frame intervals that include a WebGPU queue submission in the actual player frame. This measures rendering submissions. It does not measure screen presentation or any intermediate browser display surface.

- The Codex in-app browser, where the local demo was first opened, rendered to a 1966 × 1036 canvas. After initial loading, idle windows measured 106.5–119.5 submitted frames per second. Four movement windows measured 105.5–118.0, with 95th-percentile frame intervals of 13.9–20.9 ms. An early loading window averaged 25.7 FPS before settling. The sustained slowdown did not reproduce. See `.build-tools/playground-starter-preview/play-fps-iab.log`.
- Chrome with hardware WebGPU ran the same controller at 1191 × 627 and 1831 × 987. One 1831 × 987 run fell from 98.3 FPS idle to 87.8 FPS moving and showed more long frames. Another run measured 92.3 FPS idle and 94.8 FPS moving at the same backing resolution. See `play-fps-default.json` and `play-fps-default-baseline-2x.json` in the same directory.
- Chrome at 3751 × 2067 produced 115.3 FPS moving with the starter's default shadows, 110.1 with the smaller experimental shadow map, and 111.9 with shadows disabled. The shadow changes are unproven as a remedy in this test. See the `play-fps-*-4k.json` reports in the same directory.
- After the demo agent added its ramp and arch, Chrome measured 92.9 FPS moving at 1191 × 627 and 86.0 FPS at 1831 × 987. At the larger backing size, movement had 22 intervals longer than 29 ms over five seconds, compared with seven during the preceding idle sample. The test did not reproduce a sustained low frame rate, but shows uneven timing worth rechecking in the reported configuration. See `play-fps-default-baseline-1x-agent.json` in the same directory.

## Next reproduction target

Repeat the observed slow condition while collecting frame-presentation timing as well as WebGPU submissions. Check whether it begins immediately after Run, after changes to the preview size, or after the agent edits the scene. When a stable regression is visible, isolate the responsible update or render pass and re-run the same input sequence before and after the fix.

The shipped GLB's missing locomotion clips are independently confirmed. The [locomotion design](../../../specs/012-playground-locomotion/spec.md) covers animation behavior and frame-pacing validation for the animated starter.

## Animated starter follow-up

Two Chrome comparisons used the same WASM renderer, 1831 × 987 backing size,
and alternating five-second idle, movement, Shift movement, and repeated
movement intervals. The second comparison reversed the order of the static
and animated projects. The static starter submitted approximately 91–102
frames per second during the movement intervals. The animated starter
submitted approximately 67–98 frames per second during walk intervals and
78–95 during sprint. Three of the four animated walk intervals measured
approximately 95–98 FPS. The longer intervals were not consistently tied to
one input mode, and other native builds were running on the host. There is
no verified performance fix from these runs. Retained raw frame timing is
in `.build-tools/playground-starter-preview/play-fps-default-*-comparison*.json`.

A follow-up used the final browser Player and the same scene at two backing
resolutions. For the static comparison the fixture restored the previous model,
controller, and input bindings. Each cell below shows submissions per second
for the two walk-input windows or the one Shift+movement window. The static
controller moves at the same speed with and without Shift.

| Backing canvas | Static walk input | Animated walk input | Static Shift input | Animated run |
| --- | ---: | ---: | ---: | ---: |
| 1191 × 627 | 99–109 | 95–109 | 106 | 115 |
| 3751 × 2067 | 96–97 | 87–92 | 88 | 102 |

In both builds, the 4K movement windows included intervals above 29 ms. The
95th-percentile interval across those windows was approximately 21–28 ms in
the animated build and 28 ms in the static build. Other builds were active on
the host. This run did not reproduce consistently low FPS during movement or
establish a performance fix. The raw per-window data is in the reports with
suffix `-paired-resolutions.json`.

## Canvas presentation reproduction

The December 7 follow-up counts texture acquisitions followed by a submission
to the WebGPU canvas. The older queue-wide counter could count GPU batches from
the same frame in different animation-frame intervals. Its rates cannot be
used as the player's output frame rate.

The in-app browser used the NVIDIA Lovelace hardware adapter and a 1966 × 1036
backing canvas. During held W/S windows it produced rates between roughly 9 and
41 canvas submissions per second. Browser animation callbacks continued at
approximately 111–143 Hz in those windows. Disabling panel blur or hiding the
panel did not provide a consistent gain. An independent Chrome run at 1191 ×
627 reproduced uneven output during camera orbit and keyboard movement. Those
measurements count canvas submissions and cannot confirm the display scanout.

In a sequential Chrome comparison at 1191 × 627, the original project produced
32–38 canvas submissions per second during walk and 25–31 during orbit.
Disabling directional shadows produced 49 during walk and 46 during orbit.
Removing the individual ground-marking meshes produced 40 during walk and 35
during orbit. The combined experiment produced 54 during walk and 46 during
orbit. Those scene variants were test-only. Logs are retained in
`.build-tools/playground-starter-preview/motion-live.log` and
`motion-scene-costs.json` in the same directory.

## Browser frame pacing

`WindowGroup` already installs display-synchronized `ApplicationFramePacing`
with a 60 FPS fallback. The browser does not expose a maximum refresh rate
to that resource. `BrowserFrameLoop` ignored it and started an app-world
update on each available browser callback. A WASM profile counted 1,197 main
world updates over approximately eight seconds while the canvas produced
roughly 20–25 submissions per second. Shadows added work, and substituting
contact geometry traded one bottleneck for another during orbit. Neither
observation justifies changing the authored scene in the default project.

A scratch benchmark applied phase-preserving 60 Hz pacing to the original
player's animation callbacks. That run produced 34–39 canvas submissions per
second during orbit with a p95 interval near 49 ms. The immediately following
unpaced control produced 19–20 during orbit with p95 intervals of 107–121 ms.
The player, scene assets, lighting, viewport dimensions and browser stayed the
same. This is diagnostic evidence, with the production browser loop and
foreground behavior to be verified separately.

## Proposed remediation

Apply the existing frame-pacing resource in `BrowserFrameLoop`. Preserve its
phase across ordinary display callbacks, reset for a long interruption or a
changed rate, and keep the existing rule that an update cannot overlap the
previous update. Verify production app-world cadence and canvas submissions
during walking and camera orbit against the current unpaced build. The
browser fix uses the existing resource and does not change scene content.
