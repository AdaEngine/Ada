# Compare editor interactions in AdaUI and GPUI on Windows

Measure elapsed work per action in two optimized, offscreen renderers.
The simulated workspace contains two highlighted Rust buffers of 2,000 lines each,
seven tabs per pane, a 600-entry project list and a 24-message chat.
The reference is [GPUI Realistic UI](https://github.com/zed-industries/gpui/blob/e7aeb804605e8b220d0213e47617e23a5c258b3b/crates/gpui_platform/benches/realistic_ui.rs).

## Build in a separate directory

Use Windows x64, PowerShell 7, Git, Python 3.11 or later, rustup with Cargo,
the pinned Swift toolchain, Visual Studio 2022 C++ Build Tools, a Windows SDK with
fxc.exe and a graphics driver with Vulkan and Direct3D 11. Run in the AdaEngine root.
Use the same hardware adapter for both programs. Close competing renderers and builds.
The first build needs network access and room for both toolchains and their caches.

```powershell
python ada_tool.py doctor --profile studio
$root = "$PWD/.build-tools/realistic-ui-102"
python -m pip install --target "$root/python" resvg-py==0.6.0
$env:PYTHONPATH = "$root/python"
pwsh -File Benchmarks/RealisticUI/build.ps1 -Root $root
```

The build script accepts an optional `-VcVars` path to vcvars64.bat. It pins the
GPUI checkout, uses its Rust toolchain file, prepares the same words, tokens, icons
and fonts, and enables the SwiftPM product only for the benchmark build.
Leave the GPUI checkout in place so the executable can open the fonts.

## Inspect the workload

Run both smoke checks before timing. These use production renderers and require a GPU.

```powershell
$env:GPUI_BENCH_SCENE_STATS = "1"
$env:BENCH_MEASUREMENT = "wall-time"
$gpui = Get-ChildItem "$root/target/release" -Recurse -Filter "realistic_ui-*.exe"
Push-Location "$root/gpui"
try { & $gpui.FullName --test } finally { Pop-Location }
$env:ADAENGINE_SAGA_WINDOWLESS = "1"
$env:ADAENGINE_WINDOWS_RENDERER = "vulkan"
$ada = "$root/swift/x86_64-unknown-windows-msvc/release/RealisticUI.exe"
& $ada "$root/assets" "$root/preview" smoke
```

Require nine successes from each. Check the SAGA adapter in the log. On a multi-GPU
system, check the GPUI process in the GPU monitor. Inspect `preview/full-refresh.png`
at 1728 × 1080. The left dock is 280 px wide, the right dock is 420 px wide and the
first visible line number is 121. Check `typing.png` for the completion menu and
shadow. The smallest `window-resize.png` should be 1344 × 888. Review the other
captures for text clipping, project selection, cursor, scroll position and chat wrapping.

## Measure one action or all nine

Use a fresh output directory for each invocation. The first pair runs GPUI then
AdaUI. The second runs AdaUI then GPUI.

```powershell
python Benchmarks/RealisticUI/compare.py $root "$root/scroll" --case editor-scroll
python Benchmarks/RealisticUI/compare.py $root "$root/suite"
python Benchmarks/RealisticUI/compare.py $root "$root/suite" --report-only
```

The case names are `full-refresh`, `cursor-blink`, `typing`, `editor-scroll`,
`project-panel-navigation`, `agent-streaming`, `hover`, `window-resize` and `font-zoom`.
Record the OS, CPU, GPU and driver, toolchains and source revisions with the output.
The runner leaves the original logs and sample files in each pair's subdirectory.

## Read the results

Open `report.md` and follow each time to the raw data. Each sample starts with a
fresh workspace. Both sides warm up for at least one second and target 20 samples
over four seconds. The iteration counts adapt to warm-up cost. Divide each elapsed
nanosecond value by its iteration count and by one million. The table shows the
median and range of those sample averages. An AdaUI/GPUI ratio above one means
the measured AdaUI action took longer. A dash indicates missing or diagnostic data.

Timing includes the state change, layout, drawing and submission to an offscreen
target. GPUI uses its own frame dispatcher, caching and D3D11 queue. AdaUI uses
retained drawing groups, SAGA Vulkan and up to four submissions in flight. GPU
retirement checks, setup and readbacks are outside timed samples. GPUI's draw
counters include calibration. The runner derives warm-up actions from the number
of fixtures and Criterion 0.8.2's doubling rule. See `report.json` for counts,
durations and warnings. Actions such as hover may draw less often than they occur.
Different sample lengths change how far each interaction progresses. GPUI starts
at step zero in every sample. When even the longest AdaUI sample cannot complete
a typing, resize, zoom or hover cycle, the runner seeds the next fresh workspace
at the subsequent phase before timing. Each sample still measures whole actions.
This can increase the four-second target. Check `startSteps` and `iters` in the
AdaUI files. The report checks coverage and flags discrepancies between GPUI
window draws, GPU timing samples and action counts. In particular,
streaming appends one word per action, so mismatched counts suppress its ratio.

To isolate the effect of chat length, replay an existing GPUI sample schedule
in a separate AdaUI run. This diagnostic can take much longer than four seconds.
Compare its `iters` with the original counts before computing a ratio.

```powershell
$env:REALISTIC_UI_STREAM_SAMPLES = "$root/suite/1/gpui/realisticui/frame/agent-streaming/new/sample.json"
try { & $ada "$root/assets" "$root/replay" agent-streaming } finally {
    Remove-Item Env:REALISTIC_UI_STREAM_SAMPLES
}
```

The 8.33 ms budget is a reference for 120 Hz. The sample averages cannot establish
displayed FPS, dropped frames, per-frame percentiles or input-to-display latency.

## Separate engine changes from screen changes

Keep the original executable, assets, smoke output and sample directories together.
Build the same screen with the revised engine first. Repeat after changing the AdaUI
views. Use one output directory per version and keep the checkout containing the fonts
in place. A change to view composition can reduce the work requested by the screen
without changing how fast the engine performs the original request.

For example, after the smoke setup above, run these commands once per build with a
fresh value for `$variant`. Use the same GPU, font files, window sizes and release settings.

```powershell
$variant = "$root/engine-only"
& $ada "$root/assets" "$variant/frames" smoke
& $ada "$root/assets" "$variant/blink" cursor-blink
& $ada "$root/assets" "$variant/scroll" editor-scroll
```

Compare all nine images at the pixel level on the same machine. Check that the caret
actually disappears, entering rows contain the right lines, and the text and suggestions
change together. A row can change while its identifier stays the same. Check the selected
file, highlights, line numbers and wrapped chat after each change.

Divide the original median by the engine-only median to measure the shared change.
Divide the engine-only median by the revised screen median to measure the additional
effect of the views. Compare the final version with GPUI separately in both orders.
Treat a ratio of 1.00 or less as reaching the target for that action only when the
unrounded values meet the target in both runs and the work is comparable.

For diagnosis, enable `ADAENGINE_STALL_PROBE=1` for a separate process. The output
includes nested intervals. A list rebuild can already be part of a section update.
Exclude the initial draw of each workspace, avoid summing nested intervals, and
remove the variable before collecting comparison samples.
