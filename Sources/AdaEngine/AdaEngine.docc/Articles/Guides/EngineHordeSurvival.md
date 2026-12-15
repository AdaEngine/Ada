# Comparing Horde Survival profiles

Use the [Horde Survival package in AdaExamples](https://github.com/AdaEngine/AdaExamples/tree/main/Examples/Technical/HordeSurvival) to compare the same 2D fight across local engine revisions. It uses its pinned AdaEngine revision by default. To profile a local revision, set `ADAENGINE_PACKAGE_PATH` to the absolute path of your AdaEngine checkout before building. Check the Windows toolchain and SAGA Vulkan prerequisites before profiling on Windows.

## Collect comparable samples

From the AdaExamples repository root, build Release once and locate the executable. Running the binary directly keeps SwiftPM work out of subsequent captures.

```powershell
$package = "Examples/Technical/HordeSurvival"
swift build --package-path $package -c release
$bin = swift build --package-path $package -c release --show-bin-path
$game = Join-Path $bin "HordeSurvival.exe"
& $game --profile --seed 42 --enemies 100000 --camera overview
& $game --profile --seed 42 --enemies 100000 --camera overview --reference
```

1. Record the engine revision, resolved dependencies, CPU, GPU and driver, window size, display scaling and frame pacing. Keep the window visible at a fixed size. Let other builds and GPU work finish.
2. Repeat each command with identical settings. The default uses [ordered sprite runs](doc:EngineSpriteInstancing#Ordered-sprite-runs). The second command sets `options.reference` to true and uses the original per-sprite extraction and sorting. Both paths use hardware instancing when available. Compare `hits`, `kills`, `checksum` and peak projectile counts first. They should match for the same build and machine. A different simulation makes a timing comparison inconclusive.
3. Repeat with `--camera follow` to reduce the number of submitted sprites. Try `--no-effects` and `--no-shake` separately. Presentation changes should preserve the combat checksum. Change to `--enemies 200000` for a different workload.
4. Save the JSON line from each completed run. Reject incomplete runs, viewport changes and unexpected overflow. Keep the profiler and capture settings identical when comparing revisions.

## What the game measures

The seed is an unsigned 64-bit integer and defaults to 42. A fixed route moves the keeper through the swarm. Each frame advances one simulation tick at a nominal 60 ticks per simulated second. The first 300 ticks warm up the scene. The next 3,600 frame intervals are measured with a monotonic clock. For example, averaging 100 ms per frame would require roughly 6.5 minutes for the whole fight.

| Output | Meaning |
| --- | --- |
| `options`, `width`, `height` | Selected settings and final logical camera dimensions |
| `samples`, `elapsedSeconds` | Measured intervals and their total duration, excluding startup and warmup |
| `medianMS`, `p95MS`, `p99MS` | Frame intervals including display pacing, scheduling and work between game updates. Use a GPU profiler for device execution time. |
| `minimumLive`, `peakInView` | Smallest live entity count and largest count of enemy centers inside the camera |
| `minimumBatched` | Smallest number of enemy quads in the renderer's sprite batches. An edge sprite may overlap the view even when its center is outside. |
| `peakShots`, `peakFriendly`, `peakHostile`, `peakEffects` | Separate high-water marks. Peaks can occur on different ticks. |
| `droppedShots`, `droppedEffects` | Projectiles refused at capacity and cosmetics replaced at capacity over the entire run |
| `kills`, `hits`, `checksum` | Whole-run combat results including warmup and a deterministic digest of final gameplay state |

The HUD shows smoothed frame intervals and reciprocal FPS. SHARDS and RINGS count active friendly and hostile projectiles across the arena. FX counts airborne particles and ground stains. Manual play catches up by at most six ticks per frame, so use the scripted route for comparisons.

## Follow the work in a profiler

Every enemy owns an AdaECS slot and a Sprite. The combat simulation keeps dense state by slot and searches a local grid for hits. The optimized query updates one mutable column in traversal order. The game already knows the two enemy textures and sizes at spawn, so it can fill the groups without fetching a Sprite copy per enemy. It also groups projectiles, spray and stains by layer. The keeper and HUD stay on the ordinary path.

The game swaps reusable group storage into `AdditionalExtractedSprites.runs`. Both paths use translations and camera bounds directly. Standard hierarchy propagation and generic frustum culling are outside the enemy workload. The reference additionally retains the ordinary sprite bounds checks. Only use the grouped path for these fixed sprite families. Arbitrary per-enemy changes to texture, rotation or material would require different grouping or the general path.

For 60 FPS the frame budget is about 16.67 ms. For 144 FPS it is about 6.94 ms. Compare the median and slower percentiles with both budgets. Average FPS is `samples / elapsedSeconds`. Camera coverage in follow mode changes significantly as the swarm converges. Keep identical time windows for comparisons.

Look for `PlayHorde`, `ExtractHorde` and `SpriteRenderSystem`. In overview, the native renderer should batch one quad per live enemy. Overlapping sprites can cover one another. The batch count measures prepared geometry, independently of pixel coverage. Use a frame capture to inspect draw submission on the target device.
