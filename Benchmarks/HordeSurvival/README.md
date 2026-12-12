# Horde Survival

Keep the beacon alive on the salt flats. Cyan shards automatically seek the nearest mite, and a rotating spiral clears a path through the swarm. Large crowned mites change color before they release rings of amber shots. Move through the gaps. A brief red flash around the keeper marks a hit.

## Play on Windows

Use the engine checkout with Swift 6.3.1, the Windows C++ build tools and a Vulkan-capable GPU. Run from the AdaEngine root. The first Release build compiles the local engine and its dependencies and can take several minutes.

```powershell
swift run --package-path Benchmarks/HordeSurvival -c release HordeSurvival
```

| Key | Action |
| --- | --- |
| WASD or arrow keys | Move in eight directions |
| Tab | Switch between the keeper and the full arena |
| P | Pause or resume |
| R | Start again with the same seed and population |

The default is 100,000 live enemies. Each kill opens a local gap and immediately replaces that enemy on the perimeter. The larger preset doubles the population. For a steadier camera, append `--no-shake`. Use `--no-effects` to remove blood spray and stains.

```powershell
swift run --package-path Benchmarks/HordeSurvival -c release HordeSurvival --enemies 200000 --camera overview --no-shake
```

## Profile a repeatable fight

```powershell
swift run --package-path Benchmarks/HordeSurvival -c release HordeSurvival --profile --seed 42 --enemies 100000 --camera overview
```

The scripted run keeps taking hits after reaching one health point. It ignores manual controls, prints a JSON result after 3,900 frames and exits. Slow frames stretch wall time. Close the window to abandon a run. Only a complete JSON result counts.

The default groups compatible sprites into [ordered runs](../../Documentation/SpriteInstancing.md#ordered-sprite-runs). To measure the original preparation cost, repeat the same command with `--reference`. The two modes share the combat simulation, art, camera and frame counter. Compare the JSON field `options.reference` and check for matching combat checksums before interpreting timing differences. Run one copy at a time.

See [Comparing Horde Survival profiles](../../Documentation/HordeSurvival.md) for settings, interpretation and limitations. The [benchmark index](../README.md) lists the separate CPU benchmarks.
