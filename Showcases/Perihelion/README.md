# Perihelion

Stand on an alpine ridge at dawn as clouds and wind cross the ruins of an orbital ring. The scene uses generated 3D terrain, an explorer and an articulated ribbon, with AdaEngine's PBR lighting, atmosphere, and volumetric clouds. The Windows target uses the native SAGA Vulkan backend. The showcase installs a local half-resolution cloud pass which raymarches only up to the nearest opaque surface, then blends cloud light and opacity into the HDR scene before tone mapping.

## Run on Windows

Use Swift 6.3.1 and open an x64 Developer PowerShell for Visual Studio 2022 Build Tools with MSVC 14.44. The repository's `python ada_tool.py doctor --profile studio` shows the installed Swift, SDK, and C++ tooling. Run the following from the engine checkout.

```powershell
swift run --package-path Showcases/Perihelion Perihelion --play
```

The preview loops the camera move while the wind keeps playing. Close the window to exit.

## Record a frame or take

```powershell
swift run --package-path Showcases/Perihelion Perihelion --write-movie Takes/overlook.png --resolution 1920x1080 --fixed-fps 30 --quit-after 180 --movie-warmup 8 --movie-no-audio
ffmpeg -framerate 30 -i Takes/overlook%08d.png -c:v libx264 -crf 16 -pix_fmt yuv420p Takes/Perihelion.mp4
```

Movie Maker saves the raw game camera frames and a `.movie.json` manifest. For a still, use `--quit-after 1`. Choose a new basename for each take because Movie Maker refuses to overwrite an existing one. The capture runs on a fixed simulation clock, and the same scene runs with the wall clock in the window.

For a quicker six-second 1080p60 take, export uncompressed GPU frames and encode them with FFmpeg. The intermediate file is 2.99 GB. An interrupted take leaves a `.bgra.partial` file, which can be retained for recovery. Use a fresh basename on the next run.

```powershell
swift run --package-path Showcases/Perihelion Perihelion --raw-take Takes/overlook.bgra
ffmpeg -f rawvideo -pixel_format bgra -video_size 1920x1080 -framerate 60 -i Takes/overlook.bgra -c:v libx264 -crf 16 -pix_fmt yuv420p Takes/Perihelion60.mp4
```

## Measure the scene

```powershell
swift run -c release --package-path Showcases/Perihelion Perihelion --benchmark
```

The benchmark warms up a 1920x1080 render target and times three groups of 120 moving-camera frames. Each group finishes with a synchronized GPU readback. The reported throughput covers rendering and simulation with a final readback per group. It excludes window presentation, PNG compression, and MP4 encoding.

The default preset is the showcase cloud bank. Use `--benchmark high`, `--benchmark medium` or `--benchmark off` to replace it with an engine sky cloud tier or disable the cloud bank. Use these switches to compare cloud costs at a fixed camera path with identical geometry and height fog. Run `--profile [scene|high|medium|off]` separately for GPU pass timings.

For a reproducible 1080p midpoint frame after the cloud warm-up, run `Perihelion --still midpoint.bgra`. The output is one raw BGRA8 frame. An optional final argument selects the cloud preset, e.g. `--still midpoint-clear.bgra off`.
The native preview and offscreen benchmark pipeline render-world work with the next simulation update.
Set `ADAENGINE_PIPELINED_RENDERING=0` for a serial measurement of the same scene. The benchmark reports
simulation, app update, the final render-world join, and the final GPU queue drain plus image copy.
The extra read after the benchmark, with no new frames submitted, estimates the image readback cost
without the queued frames. On Vulkan, the image readback uses SAGA's host-cached snapshot path.

For a separate CPU/queue trace, set `ADAENGINE_STALL_PROBE=1` and
`ADAENGINE_STALL_THRESHOLD_MS=0.14` before running the benchmark, then remove those variables for
throughput measurements. Use `--profile` for GPU timestamps. CPU spans can overlap with GPU execution.
