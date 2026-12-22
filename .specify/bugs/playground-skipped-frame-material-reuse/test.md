# Material buffer reuse verification

The focused Swift Testing suite recorded the intended Red failure and passed all five tests in Green and Refactor. The tests cover reuse after a gap, bounded eviction, owner release, value edits and in-flight buffer contents.

The same Windows Chromium fixture was exercised with running, jumping, camera orbit and a 256-pixel directional shadow map. Across the first four movement windows after the recurring slowdown, the original trace recorded 597 allocations of the 656-byte material buffer size. The build with both cache fixes recorded 282. The timing varies between runs. The combined build still dropped to 24.2 canvas submissions per second in the window ending at 66 seconds, with a 95th-percentile frame interval of 88.1 ms.

Raw local evidence is in `jump-soak-material-binding-before.json`, `jump-soak-material-binding-after.json` and `jump-soak-camera-gap-final.json` under `.build-tools/playground-starter-preview/`.
