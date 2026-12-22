# Horde Survival validation

Tested on Windows x64 on 2026-12-12 with an AMD Ryzen 9 7900X, NVIDIA GeForce RTX 4070, driver 32.0.16.1088 and native SAGA Vulkan. The local engine checkout was based on `15451541`. SwiftPM built the standalone package in Release with Swift 6.3.1. The tested game executable has SHA-256 `32bdb1491820b5915815059e6c8d178c2874919d1c6ff517a43eaaf6bdd6d95a`. Other operating systems were outside this validation.

## Combat and presentation

- SC-001. A separate local Swift Testing harness ran the package's simulation files for 3,900 steps with seed 42. Every step kept the requested population. Two runs at 100,000 reached 6,786 simultaneous shots, 20,500 kills and 68 hits. At 200,000 the peak was 13,475 shots with 20,480 kills and 72 hits. Neither preset dropped shots or effects. The package tests also exercise distant pursuit, simultaneous impacts and replacement at the perimeter.
- SC-002. In frame 8 of the Vulkan API dump the overview recorded indexed draws with 99,218 small mites and 782 heralds at 100,000. The larger preset recorded 198,437 and 1,563 respectively. Both captures show successful queue submission and presentation. Counts exclude HUD, terrain, particles and projectile draws. A deliberately interrupted overview profile produced no completion record.
- SC-003. Exercised movement, view changes, resizing, pause, defeat and restart in native windows. Inspected the overview marker, gaps in enemy fire, cyan shards, blood, stationary HUD and recovery feedback. Automated tests cover decay to zero during sustained fire, oldest-first cosmetic retirement, damage and immortality during measurement.

Local evidence under `.build-tools/horde-024/` includes `combat-verified.log`, `draw100.stdout`, `draw200.stdout`, and the visual checks `Gameplay.png`, `Arena.png`, `twohundred.png`, `gameover.png`, `RestartPause.png`. Visual checks were captured during development before the final shake and collision fixes. The draw captures and simulation replay use the final code.

## Checks

`swift test --package-path Benchmarks/HordeSurvival -c release` ran the game tests. The final run reused the Release test build and passed 15 Swift Testing cases in three suites. See `tests-final.log`. SwiftLint reported no diagnostics for the package files. Checked the game guide, benchmark index and comparison article links, including the launch anchor. Exercised default play, the larger preset, invalid input and the documented profile settings.

The contribution runner recorded behavioral failures before fixes and reran the same tests after implementation and refactoring. The final regression cases exposed continuous shake, stale stain eviction, acceptance of resized profiles and a missing sentinel column at the arena's positive boundary. An earlier link failure while a game was open was excluded from behavioral evidence.

## Reproducibility

SC-004 uses seed 42 and 100,000 enemies at 1280 × 720 logical pixels. Runs A and B use follow view. C disables effects and shake. The overview run changes only the camera. All use one tick per frame, 300 warmup frames and 3,600 measured update intervals with the engine's default window pacing. Runs used hidden native windows in parallel with other work. The intervals include contention and pacing. Use fresh, isolated runs with visible windows for timing comparisons.

| Log under `.build-tools/horde-024/` | Seconds | Median ms | p95 ms | p99 ms | Minimum enemy quads batched | Peak effects |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| runA.stdout | 674.79 | 187.83 | 276.33 | 314.18 | 2,283 | 2,436 |
| runB.stdout | 674.24 | 186.02 | 276.36 | 317.51 | 2,283 | 2,436 |
| runC.stdout | 659.39 | 176.71 | 279.03 | 319.47 | 2,278 | 0 |
| runOverview.stdout | 1,319.22 | 320.91 | 526.56 | 633.79 | 100,000 | 2,436 |

Each final JSON report contained 3,600 samples, 100,000 minimum live entities, 20,500 kills, 68 hits, checksum `9cfc1deffbd4da09` and zero dropped projectiles or effects. The peak number of simultaneous projectiles was 6,786 with individual peaks of 72 friendly and 6,744 hostile.
