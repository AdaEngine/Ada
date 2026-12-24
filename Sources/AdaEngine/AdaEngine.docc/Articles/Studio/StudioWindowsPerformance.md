# Windows Studio performance

For the editing controls, see <doc:SceneViewQuality>. Record the selected mode and target
alongside the camera's physical viewport dimensions. At the same window size two modes
can render a different number of pixels.

Measure the Release executable on a visible, foreground window after startup and
shader compilation have finished. Compilation, screenshots and detailed CPU tracing
must not run during the FPS capture. Repeat with the same project, viewport,
window size and monitor for before/after comparisons.

## Reproduce

Build with `script/build_studio_windows.ps1 -Configuration release -Jobs 4`.
Launch the resulting `AdaEditor.exe`, or extract and launch the portable ZIP
produced by `script/package_studio_windows.py`.

Download the console application from the official
[PresentMon releases](https://github.com/GameTechDev/PresentMon/releases).
For PresentMon 2.6.0 x64, the SHA-256 used in this validation is
`b2a706bc6ad475749e3b7e3409263aa1e6906d45bdcf993f6dbc0f660188f1af`.
Select the Studio PID (not another running Debug instance), then run:

```powershell
PresentMon.exe --process_id <PID> --session_name AdaStudioPerf --delay 5 `
  --timed 30 --terminate_after_timed --no_console_stats --output_file editor.csv
python script/summarize_presentmon.py editor.csv --output editor-summary.json
```

The script reads PresentMon's default hybrid CSV. It reports each swapchain
separately and excludes the first interval, whose previous frame lies outside
the capture. Present FPS, display FPS, p95/p99, worst intervals and intervals
above 25 ms are distinct metrics. Missing display/GPU data stays unavailable.
Record the monitor, refresh rate, DPI, viewport size and PresentMon present mode
with each run. At 60 Hz, count displayed intervals above 25 ms as missed refreshes
and check p99 as well as p95. Average FPS can hide isolated missed refreshes.
Do not add together FPS from multiple Studio windows. The reciprocal of GPU
busy time is not display FPS. See the official
[PresentMon console documentation](https://github.com/GameTechDev/PresentMon/blob/main/README-ConsoleApplication.md)
for metric definitions.

## Compare large documents

Start each run with the same project copy and window layout. Wait for the
loading banner to disappear and check that the viewport shows the expected
content. Run each interaction at least three times. Report the median and
range, keep the individual CSVs and discard interrupted gestures or captures
that lost foreground focus. Run CPU captures and memory sampling separately.

### Shader Graph

Make a copy of a working six-card graph. Add two disconnected constants at
opposite corners, far enough away that Fit reaches the minimum zoom of 0.25.
Keep the visible cards near the midpoint of the two constants. Save this
eight-node control. In a second copy, add 500 disconnected pairs of linked
nodes to the left and right of the viewport, inside the original bounds.
For example, connect a float constant to both inputs of an Add node. Use unique IDs
for every card, keep each pair on one side and leave the six original cards
alone. Repeat with 1,500 pairs, then move the pairs above and below the
viewport. For a separate grouping test, put the extra nodes in a single group.

1. Use Fit and verify that the same six cards and their wires appear in each
   copy. Keep the inspector closed. Hold the middle mouse button and pan
   horizontally in a small arc that keeps all six cards on screen.
2. Record displayed FPS, p95, p99 and the longest displayed interval. A small
   graph is the control for this machine. Many cards visible at once or many
   wires crossing the screen are different workloads.
3. Measure wheel zoom separately. Alternate one step in and out at a fixed
   point. Time the change in a card's position, including the cost of the
   observer. This is a response measurement and does not measure photon latency.
4. Drag one card by its header. Verify that both sockets and wires stay attached,
   Escape cancels the gesture and one undo restores a completed movement. Check
   a connection crossing the canvas with both endpoints outside the view.

### Scenes and source files

Use the same 5,000 objects in a JSON scene and a block YAML scene. Keep the
camera still and the inspector open. Record idle and hierarchy scrolling in
separate runs. After loading, alternate between two visible hierarchy rows
four times, two seconds apart. Verify the last selected entity in the inspector.
Check the longest displayed interval for each click. Four stalls can be
invisible at p95. Save and reopen a disposable copy to verify the selection.

Compare source files with 1,000 and 50,000 numbered lines. For a repeatable
fixture, generate the files in the Sources folder of a disposable project.

```powershell
foreach ($count in 1000, 50000) {
    $lines = for ($i = 0; $i -lt $count; $i++) {
        '// Frame check {0:D6}  abcdefghijklmnopqrstuvwxyz' -f $i
    }
    [IO.File]::WriteAllText((Join-Path $PWD "T$count.ada"), ($lines -join "`n") + "`n")
}
```

In the first visible lines, alternate insertion and Backspace for ten events,
waiting for each edit to appear. Watch a small area of text to the right of
the caret so that blinking alone cannot register an edit. Repeat near the
middle and end when checking indexing changes. Verify the original content
after each pair and exercise undo and redo. Report input-to-visible-change
times with the observation interval. A static text view may skip presentations
between events, so the gap between frames can include user idle time.

## Hierarchy scrolling on Vulkan

In a matched Release capture, Skeletal Garden was open on an RTX 4070 at
3840 × 2088 physical pixels with Vulkan FIFO presentation. Both runs received
360 identical wheel events in Hierarchy. The updated build displayed 87.3 FPS
and 20.8 ms p99, up from 10.6 FPS and 118.1 ms p99. The slowest measured
one-second window displayed 76 frames. A separate first pass over uncached rows
averaged 65.2 FPS, with 60 frames in its slowest one-second window and 27.8 ms
p99. These are measurements for this scene and window configuration.

Hierarchy retains up to 128 recently hidden rows by entity ID. AdaUI packs the
quad and glyph vertex and index data into shared GPU uploads, preserving draw
order and clipping. The two Hierarchy captures matched pixel for pixel at the
initial and final scroll positions.

## Hierarchy selection

Debug Studio builds run the editor several times slower than Release. On an RTX 4070
with the Last Autumn `NpcLab.ascn` scene (118 entities), the RivaTuner overlay read
26 FPS (33.8 ms) for the Debug executable. For the Release profiling build
(`python ada_tool.py install studio --profile`) it read 110–138 FPS on the same 144 Hz
display, including while the camera zoomed. These are overlay readings, not PresentMon captures.
Measure Release or profiling builds; do not judge editor performance from Debug.

Selecting an entity in Release froze Studio for 1.5–1.7 s. With
`ADAENGINE_STALL_PROBE=1`, each click showed three or four consecutive frames
of 180–240 ms in `UI.Layout`. `UI.InvalidateContent` attributed most of each frame
to the Hierarchy rows: every document update rebuilt all visible rows. One
selection change rebuilt 452 UI nodes in the Hierarchy alone.

Hierarchy rows now use `LazyVStack.reusingUnchangedRows()`. A row is rebuilt only
when the hierarchy item, rename state, drop-target state or panel chrome it draws
changes. Its actions read the current sidebar, row order and geometry at the time
they run. The same click then spent 0.65–1.06 s across its frames, mostly in the
Inspector rebuilding the selected entity's component list three to five times.

Two causes made those Inspector rebuilds:

- The right panel read the active document, so selection, dirty-state and status
  changes rebuilt the panel. AdaUI re-runs the body of a child with `@State` whenever
  its parent rebuilds, and the Inspector has several. The panel now reads
  `activeDocumentIsScene` for scenes, which only changes with the document kind.
- The scene viewport reattached its decal viewport and CSG preview to the Inspector
  on every document update. Observation reports every assignment to an optional
  object reference, even of the same object. `attachSceneViewport` now skips
  unchanged objects.

With both changes a click spent 0.42–0.49 s, with its slowest frame at 140–200 ms.
The Inspector built once per selection (about 90 ms). Most of the rest was AdaUI laying
out the whole editor window on each of the click's three or four changed frames
(30–80 ms each).

Much of that layout came from environment changes that were not real:

- A node compared environments by version as well as value. Rebuilt views pass the
  environment through new virtual `ForEach` nodes, so reused descendants received equal
  values under a new version. Each one was marked for layout, and its `@Environment`
  readers were rebuilt. Nodes now use `EnvironmentValues.hasEquivalentValues`, which
  follows the setter's change rules: Hashable values compare with `==`, references by
  identity, and any other value, such as a closure, only as a copy of the same
  assignment. Draw caches keep the strict `hasSameSnapshot` (same version and values).
- A reused node equal to its new environment now keeps its previous environment and
  version. `LazyVStack` treats a version change as an environment change.
- Content built inside a modifier has no environment yet (version 0). A reused node
  copied that empty environment during the update, then had the real one restored.
  `ViewNode.update(from:)` now keeps its own environment in that case.
- An environment value that cannot be compared, such as a closure set with
  `.environment(...)`, still changes on every update, so the subtree under it still updates.

On the Studio scene viewport controls, a selection used to produce 23 environment
changes. Now it produces one: the animation controller an `.animation` modifier passes
to newly built content. With these changes a click spends 0.28–0.41 s, with its slowest
frame at 120–170 ms. The editor window update time over five clicks fell from 1,235 ms
to 740 ms.

These selection measurements used a 2560 × 1080 60 Hz display driven by the
integrated GPU, so their presented FPS is not comparable with the 144 Hz figures above.

### Live-node layout and single Inspector build

A later Release profiling pass on the 2560 × 1440 display measured each click as three
frames: the selection, the Inspector rebuild and the autosave. `UI.PlaceRoot` (window layout)
took 58, 145 and 135 ms for those frames, and the Inspector rebuild added 60–107 ms to the second frame.
An lldb sampling pass showed where the time went:

- Every reconciled update marked its node for layout even when nothing changed, so the whole window was
  measured again. Nodes now mark layout only when their own inputs change (`requiresLayoutOnEveryUpdate`).
  Engine stacks, grids, backgrounds and overlays reuse their measurements while their values and children
  are unchanged. An update adopted the layout properties of the new, not yet inserted node, which has no
  inherited stack orientation, so every update dropped and restored it; it now keeps the inherited value.
  A text field also marks layout when its character count changes, since typing need not rebuild its parent.
- Each `GeometryReader` update walked its subtree twice to swap in an animation controller and back,
  even when the subtree already had that controller. That took about 44% of window layout and is now skipped.
- A section whose escaping content closure read the same observed value as its parent was built five
  times per change: a stale observation callback rebuilt content its parent had just rebuilt, and
  `ViewContainerNode(content:)` evaluated the closure twice. The live node now takes over the
  observation of the content it adopts, and the first build uses the value evaluated for the initializer.

After these changes the same clicks measured 26–32, 60–64 and 52–58 ms of window layout, with
the Inspector built once (23–45 ms). The slowest frame of a click fell from 250–280 ms to 110–125 ms.
The autosave frame re-renders the editor because saving replaces the document in the workbench's
document list.

## Windows timing

### SAGA Vulkan buffer uploads

Record a separate run with `ADAENGINE_SAGA_TRACE=1` to inspect the ordered GPU queue.
Close Studio and relaunch it with redirected stderr before replaying the same interaction.
Count upload jobs and presentation jobs over the same interaction window. Keep this trace
disabled during the PresentMon run because logging changes frame timing.

On the Vulkan path, adjacent buffer writes up to 64 KiB each can share one submission.
An intervening draw, copy, or resource operation preserves its original queue position. The Windows GPU test
`adjacentBufferUploadsUseOneSubmissionOnEitherSideOfACopy` checks both the submission count
and the copied and final bytes for overlapping writes.

On an RTX 4070, a Release run of the Skeletal Garden camera orbit at a maximized
2560 Ãƒâ€” 1392 logical window measured 24.97 displayed FPS, 71.51 ms p95 and 118.06 ms p99
with the upload, buffer reuse and draw grouping changes. Its longest displayed interval
was 1,106.59 ms. The earlier run at the same window size measured 11.97 displayed FPS,
138.91 ms p95 and 159.74 ms p99. The intermediate run started facing slightly differently.

Windows can queue later graphics work while a submitted frame waits for GPU completion.
Completion callbacks retain submission order and run after the GPU ticket completes.
Run timing comparisons with `ADAENGINE_SAGA_DEBUG` disabled because that mode waits
for every submission while collecting device errors.

Three further Release runs with this queue change and the original camera pose measured
31.50Ã¢â‚¬â€œ31.89 displayed FPS at a 2560 Ãƒâ€” 1032 logical window, 66.69Ã¢â‚¬â€œ66.71 ms p95 and
83.35Ã¢â‚¬â€œ99.98 ms p99. The longest interval was 100.21 ms. These runs used a 60 Hz display
and independent flip. The original baseline used a taller window on another display
with composed flip. Captures are under `.build-tools/windows-studio-frametime`.

A matched Release replay on the 60 Hz display used a 2560 Ãƒâ€” 1032 window, the same
initial camera pose and hardware-composed independent flip. Displayed FPS rose
from 12.23 to 27.33. The p95 interval moved from 149.91 to 66.78 ms and p99 from
166.67 to 100.02 ms. Two additional pairs started at the same pose and display
size. Across all three pairs, the stock build measured 10.61Ã¢â‚¬â€œ12.23 FPS and the
updated build 27.33Ã¢â‚¬â€œ28.82 FPS. The stock build used composed flip in two runs.
The updated build used hardware-composed independent flip in all three. Its p95
of 66.78Ã¢â‚¬â€œ83.32 ms falls short of the 16.67 ms frame budget for steady 60 FPS.

On the same 60 Hz display, three split-pane drag runs improved from 10.95Ã¢â‚¬â€œ11.20 to
29.35Ã¢â‚¬â€œ30.57 displayed FPS. The p95 interval moved from about 283 ms to 167Ã¢â‚¬â€œ183 ms.
Three code scrolling runs in HordeSystem.ada measured 22.70Ã¢â‚¬â€œ22.91 FPS before and
22.09Ã¢â‚¬â€œ22.49 after, with p95 near 66.67 ms in both builds.

### Camera orbit and presentation

To diagnose an orbit hitch, capture the same motion twice. Use PresentMon with
tracing disabled for the display intervals, then use Studio's CPU profiler for
render graph and scheduler timings. The profiler's render nodes measure CPU
command encoding. GPU busy time comes from the PresentMon capture.

In a Skeletal Garden CPU capture, the median 3D render graph took 5.18 ms.
Directional and local shadow encoding accounted for 1.89 ms and 1.38 ms of
that time, respectively. The Vulkan adapter rendered the existing shadow,
geometry and post-processing passes at the scene's configured quality.

The Vulkan backend now shares identical image views and immutable descriptor
sets within each submission. A present can be queued as soon as the copy to the
swapchain is submitted. Its semaphore orders the copy before display, and the
copy fence still protects the source texture and the recycled command pool.

Measure input response separately from display FPS. A window can keep presenting
at the monitor's refresh rate while showing scene textures rendered from older
camera positions. Use native right-button drags and time the first matching
viewport pixel change. Repeat several times on the same display and report the
sample count, median and worst delay. Screen sampling and rendering can affect
each other, so keep this run separate from the clean PresentMon run.

The Skeletal Garden input probe used a maximized 2560 Ãƒâ€” 1032 logical window on
the 60 Hz display. It moved the mouse through Win32 and sampled a viewport patch
until the scene changed. Across 14 movements per build, median response fell from
230.62 ms to 153.71 ms when the window queue was bounded. A one-frame scene queue
reduced it to 69.03 ms, with 84.51 ms for the slowest sample. That configuration
displayed about 52 FPS in two clean PresentMon runs. In the separate continuous
mouse probe the viewport changed about 20 times per second. The measurements
motivated keeping an additional scene frame in flight while eliminating early
UI redraw requests from camera orbit events.

With the two-frame scene queue and the redraw change, the input probe measured
88.01 ms and 118.04 ms median response in two runs of 14 movements. The worst
movement in the first run took 326.47 ms. The worst in the second took 139.03 ms.
The continuous pixel probe saw about 48 viewport changes per second, compared
with about four in the previous Release. In two clean PresentMon runs with
approximately 96 native mouse movements per second, the new build displayed
52.12Ã¢â‚¬â€œ52.62 FPS. Display p95 and p99 were about 33.35 ms. GPU busy p95 was
7.44Ã¢â‚¬â€œ8.06 ms. A separate trace measured 51.43 submitted scene frames per
second. Its largest interval between pass submissions was the 11.09 ms median
from window upscale to the next directional shadow pass, which spans window
presentation and preparation of the next frame. The orbit remains below the
steady 60 Hz target at this load.
Both builds were also captured from the same stationary camera at 2560 Ãƒâ€” 1032.
The screenshots show matching geometry, shadows and lighting. The robots were
captured at different animation phases. The raw captures are under
`.build-tools/windows-studio-frametime/phase3-*`.

Windows Vulkan keeps up to two outstanding presents per window. The app can
prepare one frame while its previous frame finishes. The foreground window can
pace the update loop through its FIFO swapchain. Hidden windows and skipped
frames use the timer, and other windows never wait to acquire a swapchain image.
A skipped acquire can retry the latest backbuffer on the next visible update.
The Windows editor viewport allows two outstanding scene renders. It keeps
applying camera input while the GPU finishes that frame, then renders the latest
camera pose as soon as another target is available.
Camera orbit updates prepare companion overlays for the matching scene frame.
They request a window redraw when that frame is published.

### Camera inspector during orbit

An expanded camera inspector contains many fields below the visible scroll
area. Studio skips recording those rows while they are offscreen and reuses
the drawing groups of visible rows when their contents are unchanged. The
fields stay mounted and can still be reached by scrolling.

To reproduce this workload, select the scene's authored camera and keep its
inspector and Environment 3D component expanded. Set **Debug View** to **None**
to measure the normal scene, then orbit with the right mouse button. Keep the
same viewport dimensions and authored rendering settings for each capture.

On Windows Vulkan with an RTX 4070, two paired Release captures used the same
camera selection, scene and 1575 × 912 viewport. Displayed frame rate rose from
12.5 to 33.1 FPS in the first pair and from 15.0 to 43.6 FPS in the second. The
99th-percentile display interval fell from 100.1 to 50.0 ms and from 100.0 to
33.4 ms respectively. The median gap between the recorded submissions for the
scene's 2D pass and Studio's 2D pass fell from 47.0 to 9.7 ms in separate traces.
The scene uses its normal lighting with the Light Count debug view turned off.

The lower inspector fields remained reachable by scrolling. A native smoke test
focused the Vignette Radius input and verified that it appeared again after
collapsing and re-expanding its group. A separate 14-sample mouse-to-screen
capture measured a median of 131 ms using the first detected change in a viewport
patch. The measured frame rate and latency leave room for further work.

To trace a single movement, launch Studio with `ADAENGINE_VIEWPORT_LATENCY_TRACE=1`.
Match the viewport's `update`, `callback`, `complete` and `publish` records by
texture identity and time. The pool reuses textures. Pair the records within the
same frame before comparing them with the native input and presentation trace.
Run the frame-rate capture separately with tracing disabled.

One full frame of delay came from camera transform propagation. Orbit updated
the preview camera's local transform during pre-update. The camera system read
its previous world transform, which the transform system refreshed in post-update.
The root preview camera now supplies the new world transform to that frame's
camera system and overlay snapshot.

In an instrumented run, 13 movements could be matched through the window
submission to the first changed viewport pixel. Median elapsed time was 101 ms.

| Interval | Median |
| --- | ---: |
| Injected mouse move to viewport input handler | 12.4 ms |
| Input handler to updated camera snapshot | 4.5 ms |
| Camera snapshot to GPU completion callback | 23.4 ms |
| Callback to delivery on the main actor | <0.1 ms |
| Main actor delivery to publication of the completed texture | 5.7 ms |
| Publication to sampling the texture for the window | 6.0 ms |
| Sampling to queuing the window present | 0.3 ms |
| Queuing to acceptance by SAGA | 2.7 ms |
| SAGA acceptance to present ticket retirement | 7.7 ms |
| Ticket retirement to first changed pixel in desktop capture | 39.1 ms |

The last interval includes desktop composition and screen sampling. Measuring
physical display response requires an optical measurement. The individual
medians come from separate intervals and need not add up to the end-to-end median.

Windows Vulkan can reuse static shadow tiles while editing a scene. Animated
casters still draw into their own layer and the renderer combines both layers
at the authored atlas resolution. Orbit invalidates a static list when its light
projection changes or when a caster's LOD or distance limit depends on the
camera. Play mode uses the scene's normal renderer. A Vulkan regression compares
the directional and spot shadow maps and the composed image against a full
redraw on the first frame after camera, pose, light, topology and atlas changes.

The Windows editor asks SAGA for the latest completed Vulkan frame at each
display refresh. With the matching SAGA checkout, Studio uses FIFO Latest Ready
when the device and Win32 surface support it. SAGA checks both the KHR and EXT
forms of the extension. Other drivers use mailbox when available, then FIFO.
In mailbox mode Studio targets at most 120 updates per second while waiting for
the next frame. Input can wake the timer early.
The native game player keeps its existing presentation policy.
Source builds need the matching SAGA checkout, selected with
`ADAENGINE_SAGA_PACKAGE_PATH`. The Windows distribution includes it in `BuildSDK/SAGA`.
The older pinned SAGA release uses FIFO.

Windows Desktop Duplication provides the update timestamp for the first desktop
frame whose viewport pixels reflect an injected mouse move. In a 14-movement FIFO
trace, the median time to that desktop update was 98.9 ms. The median from the
camera snapshot to the render callback was 22.9 ms. A further 34.0 ms elapsed
from retirement of the window submission to the changed desktop image.
In an experimental mailbox capture, the corresponding end-to-end median was
50.4 ms. These measurements end at the desktop image and exclude monitor scanout.

When profiling AdaUI shape uploads, record both the interval between calls to
Present and the interval between displayed frames. In four matched Release
runs (original, packed buffers, packed buffers, original), the camera followed
the same orbit in Skeletal Garden with its inspector expanded and Light Count
off. On the RTX 4070 and a 60 Hz display, packing line and circle geometry cut
SAGA command-list submissions from 67.76 to 44.67 per Present in separate
instrumented captures. The p99 interval between Presents was 17.05 ms before and
17.12 ms after. The p99 interval between displayed frames was 32.59 ms before
and 33.57 ms after. PresentMon reported `Composed: Copy with GPU GDI` in all
four runs. Use the reported presentation mode when comparing captures across
machines or display configurations.

With the same packed buffers, switching the test build to FIFO produced
`Hardware Composed: Independent Flip` on that display. Two orbit captures gave
display p99 values of 16.72 and 16.76 ms. The longer capture had five intervals
over 25 ms among 3,594. In separate tests with 14 mouse movements per mode, the
median time from injected movement to the first desktop frame with a detectable
change in the sampled viewport region rose from 61.6 ms with mailbox to 99.4 ms
with FIFO. Measure both pacing and input response
when evaluating a change to the Studio presentation policy.

To locate the FIFO input delay, match each injected movement to its viewport
texture by the `receive`, `update`, `callback`, `complete`, and `publish`
records. In separate traced runs, the median time after publication until a
detectable viewport change rose from 17.6 ms with mailbox to 66.2 ms with FIFO.
This interval includes drawing the viewport texture into the window, queuing
the window for presentation, and desktop output.

Requesting at least three swapchain images with FIFO Latest Ready reduced median
mouse-to-desktop delay from 100.3 to 66.1 ms in an untraced repeat using 14
movements per mode.
On the RTX 4070, a separate minute-long orbit yielded a 16.81 ms display p99
with four missed refresh intervals, compared with 16.78 ms and zero misses for
plain FIFO. A run during a parallel Swift build reached 33.34 ms p99, with the
long intervals concentrated around the build. Close compiler and profiler jobs
when comparing the two modes. Repeat after display changes. With only the 60 Hz
display connected, plain FIFO ran at 58.26–58.43 FPS and FIFO Latest Ready ran at
57.40–59.60 FPS. The pooled display p99 was 33.34 ms for both modes. Median
mouse-to-desktop delay was 132.5 ms with FIFO and 66.2 ms with FIFO Latest Ready
in separate 14-movement tests on that configuration. A native API capture
confirmed that Vulkan created the FIFO Latest Ready swapchain with three images.

For a moving multi-cascade camera, the Windows Vulkan editor draws directional
shadows directly into the output atlas. The two-layer cache would rebuild its
static tiles and composite them again on almost every orbit frame. After two
stationary frames the editor resumes static tile reuse. Local light shadows keep
their independent cache throughout the orbit.

Four captures of the same release, Skeletal Garden scene, and expanded camera
inspector on the RTX 4070 produced 59.96, 57.76, 59.43, and 59.83 displayed
FPS over 30 measured seconds each. The second capture had 67 refresh intervals
longer than 25 ms. Its 99th-percentile display interval was 33.35 ms, versus
16.79, 16.85, and 16.80 ms in the other runs. The monitor refreshed at 60 Hz.
The final installed release had a 66.1 ms median from native mouse movement to
the first changed desktop image, across 14 movements with Light Count off.

During a 20-second orbit measured with Windows Performance Recorder, Studio
missed 59 refreshes. PresentMon recorded 57.05 displayed FPS, a 33.36 ms 99th-percentile
display interval, and 7.37 ms of GPU busy time at the 95th percentile. For
frames with a missed refresh, the median interval between presents was 19.8 ms
and the GPU was busy for 6.6 ms. For frames that met the refresh, the respective
medians were 16.6 and 6.3 ms. In the
aligned scheduler sample, 47 displayed frames missed a refresh. Across Studio
threads, the median number of observed transitions from ready to running in the
corresponding CPU intervals was 495, versus 466 for frames that met the refresh.
The longest observed ready-to-running delay in the missed group was 0.26 ms.

About 11,770 of 56,914 Studio CPU samples in the aligned interval included the
Swift dispatch worker-pool monitor calling Windows `GetThreadWaitChain`. That
monitor counts runnable workers. Other sampled work included Vulkan fence waits,
draw validation and command recording. ETW reported dropped events, and background
build and antivirus processes were active. Use these samples to locate CPU costs.
Use an uninstrumented PresentMon run to judge delivered frame rate.

Three subsequent 30-second captures of the installed build with WPR off
delivered 57.10, 55.46, and 56.67 FPS while other Swift builds were active.
All three had a 33.35–33.36 ms 99th-percentile display interval.

### Test the Direct3D 12 backend

An opt-in Windows development build can use SAGA's Direct3D 12 runtime. Build against a
SAGA checkout with `D3D12Backend.makePresentableDevice` and multi-target rendering support.
The packager verifies and bundles the paired `dxcompiler.dll` and `dxil.dll` libraries.

```powershell
$env:ADAENGINE_SAGA_PACKAGE_PATH = 'C:\src\SAGA'
$env:ADAENGINE_ENABLE_D3D12 = '1'
python ada_tool.py install studio --destination .build-tools/ada-studio-d3d12 --no-shortcut
$env:ADAENGINE_WINDOWS_RENDERER = 'direct3d12'
& .build-tools/ada-studio-d3d12/AdaEditor.exe
```

The startup log reports the selected renderer. Set `ADAENGINE_WINDOWS_RENDERER=vulkan` for
a comparison using the same build, project, window, and input scenario. Standard Windows
launches still select Vulkan. Explicit Direct3D 12 selection reports initialization errors
if device creation or DXC setup fails.

Wait until the scene loading panel closes before timing an interaction. For scenes
loaded asynchronously, Studio keeps that panel visible until it publishes a viewport
frame prepared with the installed scene. This prevents the sky and grid from briefly
appearing alone between entity installation and the first completed scene frame.

Direct3D 12 batches adjacent small uploads while keeping their order relative to draws,
copies, reads, and resource destruction. Allocating a fresh buffer can happen before
those writes are submitted without sealing the batch. Studio limits outstanding window presentations
and uses its static shadow cache. AdaUI can share storage for line and circle vertices
and indices when the selected SAGA runtime reports support for those combined bindings.
SAGA reuses command allocators, command lists, and upload memory after their GPU fences
retire. Its Direct3D 12 command queue admits command lists and DXGI presentations in order
while keeping resource retirement and readback tied to completion. Recorded draws reuse
matching attachment descriptors and sampled-resource tables inside a command list.

On the RTX 4070, Studio loaded and rendered Skeletal Garden through Direct3D 12.
Three Release camera orbit runs on the 60 Hz display measured 6.06Ã¢â‚¬â€œ6.76 displayed FPS
and 199.99Ã¢â‚¬â€œ233.33 ms p95. This backend remains opt-in while the 3D frame time and
compatibility checks are still open.

A later paired Release capture used the same 60 Hz monitor, camera pose, open camera
inspector, 1575 by 882 render area, and disabled Light Count view. Displayed FPS went
from 7.57 to 27.48. The 99th-percentile display interval fell from 152.83 to 50.03 ms.
In separate 14-movement captures, the median delay to a changed desktop image fell
from 380.79 to 130.99 ms. The present mode changed from composed flip to hardware
composed independent flip. The new run's GPU busy p99 was 15.05 ms, and PresentMon
reported a median 23.22 ms of GPU idle time within a frame's GPU work interval.

SAGA now reuses a standard-size shader-visible descriptor page when it resets a
completed Direct3D 12 command list. Recording skips repeated graphics state bindings
and restores the graphics pipeline after a compute command changes it. Texture
creation provides Direct3D 12 with preferred clear values for render attachments.
Each render pass continues to use its requested clear value.

The next paired Release capture used 32 seconds of the same native orbit replay on
the RTX 4070, the open camera inspector, a 1575 by 882 render area, and Light Count off.
Displayed FPS rose from 29.01 to 48.39 and the p99 display interval fell from 50.02 to
33.36 ms. Both runs used hardware composed independent flip. In 14 mouse movements
per build, the median time to the first detected pixel change fell from 166.15 to
100.19 ms. Pixel changes were sampled in a fixed viewport region using BitBlt.
The intermediate descriptor and graphics-state build reached 40.79 FPS and recorded
88.38 ms median input latency in its capture. The final build's p99 GPU busy time
was 9.18 ms. The 60 Hz frame budget remains 16.67 ms.

Direct3D 12 uses implicit transitions for eligible reads of buffers and
single-subresource color textures. The command recorder tracks the promoted
state and still records a barrier before changing a promoted read to a write.
Depth, stencil, and multi-subresource textures use explicit barriers.

In a later paired orbit on the same monitor, the prior build displayed 40.72 FPS
and the build with implicit reads displayed 43.64 FPS. The share of display intervals
longer than 25 ms fell from 47.1% to 37.3%. The p99 display interval remained around
33.4 ms. Separate desktop-duplication measurements on 14 mouse movements per build
gave median input delays of 83.30 and 81.92 ms.

### Text selection

Code selections no longer publish changes to the observed document array or run
the active-document callback. Commands obtain the current range and selected text
through the workbench's document snapshots. Caret geometry lives in a separate
observable object read by the completion overlay; moving it does not rebuild the
code view and recompute syntax spans.

Window dispatch coalesces consecutive left-button moves only while a text editor
owns an active selection drag. Press/release, modifiers, keys and window boundaries
remain ordered. Other drags retain every point, as does the raw input stream and
its scene-picking blocks.

`EditorTextInteractionPerformanceTests` mounts the production code view and checks
that changing the selection performs zero view rebuilds, preserves current command
snapshots and does not edit the document. It also exercises captured selection
through `UIWindow`, including input boundaries. The 26 focused Windows tests in
this suite, hover input, selection hints, file search, completion layout, scroll
indicators and split panes pass. This is UI work-count validation, not a displayed
FPS claim. Logs and capture experiments are in `.build-tools/text-interaction-perf`.

For displayed selection FPS, distribute mouse positions over time or capture
native input. A burst ending at the same position each frame becomes one visible
selection update after coalescing, so its present rate cannot establish smoothness
or be compared with the former intermediate redraws. Discard captures interrupted
by manual input, inactive windows, screenshots, startup or a crashed process.

On 2026-10-31, a foreground Release comparison used Last Autumn, a maximized
2560x1392 client, collapsed project tree and the same code font. A repeated
34-position selection scenario with 1 ms waits measured 20.89 displayed FPS before
and 52.10 after. Median display interval fell from 34.75 to 6.95 ms; p95 fell from
41.71 to 13.89 ms. These averages include gaps between automation requests.
A separate single continuous gesture with 480 positions recorded 340 frames over
2.55 seconds: 132.64 displayed FPS, 6.97 ms p95 and 13.88 ms p99. One 180.56 ms
interval remained, so this does not establish a steady 140 FPS guarantee.

Scrolling HordeSystem.ada with the same timed wheel scenario measured 27.41 FPS
before and 28.39 after, with p95 near 62.51 ms in both captures. These changes do
not resolve the scrolling bottleneck. The native Windows checks also verified
selection, wheel scrolling and Find prefilling `medkit` after a double click.
The text context menu opened and dismissed in both builds without a crash in this
run; the earlier native-window creation crash remains an unreproduced issue.
Captures, summaries and replayable scenarios are under
`.build-tools/text-interaction-perf/native-validation`.

### Camera navigation and annotation presentation

SceneView queues completed GPU frames; its annotations must describe the displayed
texture, rather than the latest navigation state. The viewport now records grid
and gizmo commands when a scene frame is scheduled and publishes that snapshot
with the texture at the next UI tick. GPU completion only marks the queued frame
ready, preventing a texture swap between UI extraction and submission. Resize
and shutdown discard pending snapshots with their targets; the displayed snapshot
scales with its texture while render-target resizing is pending.

Annotation Canvas nodes check their drawing revision synchronously, retaining
unchanged commands and tessellation without asynchronous view reconciliation.
3D rotation no longer rebuilds hidden rulers or unchanged status text. Marker
projection shares one camera matrix per annotation snapshot, and circular icons
use the existing ellipse primitive instead of tessellating paths.

The initial Skeletal Garden rotation reproduction recorded CPU frame p95 of
72.89 ms, with UpdateWindowManagerSystem p95 of 25.70 ms and UI tessellation p95
of 8.20 ms. This diagnostic capture includes tracing overhead and is not display
FPS. Its summary is `.build-tools/performance/viewport-sync-baseline-cpu.json`.

A subsequent foreground baseline used the default camera at `(0, 6, -10)`,
the maximized 2560Ãƒâ€”1032 client, a 1675Ãƒâ€”852 viewport, and a repeated right-button
rotation through the normal Main-world input path. With no compiler or detailed
profiler running, a 10-second PresentMon capture measured 40.81 ms mean displayed
interval, 65.83 ms p95 and 72.44 ms p99 (24.51 displayed FPS). The matched input
scenario and executable hashes are in `.build-tools/performance/viewport-sync-*`.
Post-change captures from inactive windows are discarded: the editor suspends
scene rendering while inactive, so those CPU timings cannot establish a speedup.

An active post-change CPU diagnostic during concurrent compilation measured
UpdateWindowManagerSystem p95 of 3.14 ms (the foreground baseline was 29.53 ms).
Its CPU frame p95 was 46.04 ms, but the background load and slightly different
camera pose prevent treating that capture as a controlled frame-time comparison.
See `.build-tools/performance/viewport-sync-after-background-build-cpu.json`.

At the user's request to leave other builds running, the final 10-second
PresentMon check ran with Windows/WSL compilation in the background. The active,
maximized Skeletal Garden window repeated the same default-camera rotation.
It recorded 23.26 ms mean displayed interval, 34.72 ms p95, 36.98 ms p99 and
43.90 ms maximum (42.99 displayed FPS; 427 measured intervals). This is a useful
post-change runtime observation, not an isolated before/after benchmark: the
baseline above had no compiler load. No detailed CPU profiler or screenshots
ran during this PresentMon capture. The executable was the subsequently staged
`standalone-studio/AdaStudio-exports-final-20261016-windows-x86_64/AdaEditor.exe`,
which includes the viewport fix and the concurrent export work.
Capture: `.build-tools/performance/viewport-sync-after-background-build.csv`;
summary: `.build-tools/performance/viewport-sync-after-background-build-summary.json`.

The Release product builds and opens Skeletal Garden. Twelve focused engine/UI
tests and thirty editor tests pass, covering out-of-order GPU completion,
synchronous annotation publication, retained commands, resized annotations,
camera transitions and transform interaction. The broader headless clipping and
depth-grid suites currently hit SPIRV-Cross's existing combined-sampler error
when loading text/sprite shaders; they are not counted as passing validation.
Logs: `.build-tools/viewport-sync-engine-verified-tests.log` and
`.build-tools/viewport-sync-editor-final-focused-tests.log`.

### 3D scenes in the 2D viewport

Skeletal Garden reproduced a steady 120.51 ms mean CPU frame in 2D mode,
including 103.27 ms mean in `UpdateWindowManagerSystem`. UI preview preparation
sorted every runtime entity and decoded authored hierarchy transforms before
checking for a `UIComponent`. This ran every UI update even in scenes without UI.
The preview now filters active authored UI entities first, returns immediately
when there are none, and sorts/resolves transforms only for UI candidates.

The foreground baseline used the same maximized 2560x1032 client and 1675x852
viewport, with a stationary orthographic camera. A separate 10-second PresentMon
capture during compilation measured 142.84 ms mean displayed interval and
182.60 ms p95 (7.00 FPS), while GPU busy time averaged 12.13 ms. Background
builds were left running as requested; these timings are observations under
varying system load, not an isolated benchmark. Baseline files are
`.build-tools/performance/viewport-2d-before*`.

The rebuilt Release editor reduced mean UI update work to 0.94 ms (1.18 ms p95)
in a separate detailed CPU capture; total CPU frame time averaged 30.22 ms with
tracing enabled. Without tracing, a 10-second stationary PresentMon capture
measured 27.53 ms mean display interval, 36.65 ms p95 and 36.32 FPS. A second
10-second capture while panning measured 29.45 ms mean, 41.33 ms p95 and 33.95 FPS.
Both used the same viewport, default 2D center and zoom 150. Input passed through
the normal Main-world mouse route, and a separate 120-pixel drag moved the camera
from x=0 to x=-0.8 as expected before returning to x=0. The editor stayed active;
the Android emulator and test compilation remained running. These are loaded
system observations, not a claim of steady 60 FPS. Captures/summaries are
`.build-tools/performance/viewport-2d-after*`; the staged executable is
`.build-tools/viewport-2d-package/AdaStudio-viewport-2d-local-windows-x86_64/AdaEditor.exe`.

Release and the editor test product build successfully. All 30 tests in the
viewport presentation, scene UI preview, gizmo and transform-interaction suites
pass. The file-backed UI preview case now runs with both zero and 539 additional
scene objects, including pan/zoom retention and removing the last UI entity.
Logs: `.build-tools/viewport-2d-release-build.log`,
`.build-tools/viewport-2d-tests-build.log`, `.build-tools/viewport-2d-focused-tests.log`.

### Previous Windows measurements

Hierarchy and project-tree hover state previously lived on the whole sidebar.
Moving between rows rebuilt the panel, including the hierarchy's scene/resource
projection. Row-local hover state and leaf drawing groups now retain unaffected
rows and their cached drawing commands. On Windows Debug, synthetic pointer events
through the production `UIContainerView` path reduced maximum rebuild counts from
91 to 10 for a 539-entity hierarchy and from 67 to 6 for a 600-file tree. Motion
within the same row performs no rebuild. A draw-command regression also verifies
that hovering one row changes only that row's cached layer revision. These are
UI work counts, not a native displayed-frame-time measurement.

Window input dispatch also coalesces consecutive button-free mouse moves before
delivering them to UI. Every raw event and its scene-picking block remains available
to scene consumers. Presses, drags, scrolling, keyboard input, modifier changes and
window boundaries preserve event order. The regression sends 128 moves between UI
updates through a real `UIWindow` and the production sidebars. In Windows Debug,
unbatched hierarchy input caused 1275 rebuilds in 560 ms; batched input stayed at
10 rebuilds and at most 11 ms. The 600-file tree went from 765 rebuilds in 546 ms
to at most 6 rebuilds and 9 ms. These timings cover input/update/layout, excluding
tessellation, rendering and display. Neighboring row caches retain their revisions.
Ten focused tests passed, including input ordering and raw-event preservation;
logs: `.build-tools/hover-burst-tests.log`. This does not establish a display FPS.

The optimized editor was rebuilt and opened on Skeletal Garden's 539-entity scene.
A subsequent 30-second PresentMon capture, with no compiler running, measured
53.84 displayed FPS, 18.58 ms mean display interval and 24.20 ms display p99.
Present p99 was 21.89 ms. The capture did not establish continuous rapid pointer
motion; use the burst regression for the bounded input-work comparison above.
Capture and environment metadata: `.build-tools/performance/hover-release-editor.*`.
The locally staged Release executable is `.build-tools/hover-release-studio/AdaEditor.exe`.
Later spot checks showed 27Ã¢â‚¬â€œ28 ms on the overlay while background CPU activity
was present. The bounded capture is not a guarantee of sustained 60 FPS.

Scene selection previously passed complete terrain payloads through Yams' Codable
sequence encoder. A Windows debugger capture during a Skeletal Garden viewport click
located the stall in `EditorSceneViewportModel.selectEntity` Ã¢â€ â€™ `encodedYAML` Ã¢â€ â€™
`Node.Sequence.replaceSubrange`, while encoding a 4225-element payload array.
`EditorSceneValue` now constructs collection nodes in bulk. Viewport document updates
reuse the parsed model instead of decoding the same YAML twice, and selection/foldout
changes preserve the preview's runtime entities. The scene selection regression suite
exercises a real viewport click with 8192 terrain vertices, selection persistence,
scalar round trips, and runtime retention across editor state changes.

`Time.absolute` uses QueryPerformanceCounter and caches its immutable frequency.
The previous Foundation uptime clock advanced in approximately 15 ms steps on
the tested Windows Swift toolchain. That is too coarse for a 16.67 ms frame.
Microsoft documents QPC's monotonic interval clock and fixed frequency in
[Acquiring high-resolution time stamps](https://learn.microsoft.com/en-us/windows/win32/sysinfo/acquiring-high-resolution-time-stamps).

Studio requests display synchronization on Windows. The existing WebGPU FIFO
swapchain provides the visible window's pacing; the Windows application loop
does not add another `Task.sleep` after a display-paced frame. Fixed-rate,
headless and fully hidden/minimized configurations retain the timed fallback.
This also lets Studio follow monitors with refresh rates above 60 Hz.

## Validation machine

2026-10-15: Windows 11 Pro 10.0.26200, Swift 6.3.1, Ryzen 9 7900X,
32 GB RAM, NVIDIA RTX 4070, D3D12/WebGPU. Native `EnumDisplayDevicesW` /
`EnumDisplaySettingsW(ENUM_CURRENT_SETTINGS)` report the attached primary display
as 2560Ãƒâ€”1080 at 144 Hz. CIM's video-controller inventory instead reported stale
60/143 Hz adapter modes; do not use that inventory as the active monitor rate.
Editor captures use the primary display, a maximized 2560Ãƒâ€”1032 client and the
existing My_Gam scene with one root entity.

The baseline at commit `9188df5c`, before timing changes, recorded 32.58 present
FPS and 32.58 displayed FPS over 29.56 seconds (963 measured intervals).
Present p95/p99 were 32.27/390.50 ms, with a worst interval of 426.41 ms.
GPU busy time averaged 4.18 ms, with p95 7.48 ms. Replacing the clock alone
left the extra sleep in place: 28.53 present/display FPS, p95 32.42 ms.
With the display-pacing change, 30-second captures recorded:

| Workload | Present FPS | Display FPS | Present p95 / p99 | Worst present interval |
| --- | ---: | ---: | ---: | ---: |
| 2D editor, idle | 143.99 | 144.00 | 7.37 / 7.81 ms | 12.63 ms |
| 3D editor, idle | 143.95 | 143.94 | 7.39 / 8.41 ms | 14.79 ms |

Both idle captures had zero intervals above the 16.67 ms budget for 60 FPS.
Input testing then exposed another issue: native wheel zoom reached 123.75 FPS
on average but had p99 96.66 ms / worst 111.28 ms. A separate 500 ms CPU capture
located a 231 ms update in `AdaUI.UpdateWindowManagerSystem`; it is diagnostic
evidence, not an FPS measurement. Caption hit-region collection previously walked
the whole UI twice on each layout, including content outside the caption. It now
uses one pass, filters controls by caption geometry before protocol checks, and
prunes clipping ancestors outside the caption while preserving overflowing controls
in non-clipping containers. Camera movement also updates a localized observable
presentation model for the rulers/status rather than rebuilding the viewport host.

The larger Skeletal Garden scene (539 entities) exposed a second caption issue.
The command closure in the caption environment was recreated on every layout.
Environment comparison treated each closure-bearing value as changed, invalidating
geometry content and reconciling the complete hierarchy again. With a game window
open, a bounded CPU capture recorded 2282.01 ms in `AdaUI.UpdateWindowManagerSystem`;
PresentMon measured 0.427 present/display FPS per window (five intervals spanning
11.71 seconds, worst 2352.39 ms). This is a UI stall, not the reciprocal of GPU time.
Caption presentation now has a stable, weakly window-bound command target and
value equality for its visible state. The hierarchy uses lazy rows with a 34-point
height estimate, keeping distant entities accessible through scrolling.

The editor navigation camera now inherits the active authored camera's background,
IBL and quality settings. Previously it used a separate default environment and
forced reflections on in 3D, so the preview did not match Run. Authored lighting
values are preserved; comparison screenshots must use the same pose and settings.

After the stable caption fix, the same 539-entity garden recorded 34.79 present
FPS in the maximized editor (p95/p99 30.80/32.49 ms, worst 42.70 ms). Running
the game alongside its editor preview recorded 13.30 FPS per native window
(p95/p99 90.74/94.68 ms, worst 147.14 ms). These intermediate captures are
`garden-final-idle.csv` and `garden-final-game.csv`; their names predate the
subsequent annotation caching and inactive-preview changes and do not describe
the final implementation. They establish that removing the multi-second UI stall
alone did not achieve 60 FPS on this scene.

The next changes retain the grid and gizmo drawing groups until navigation or
scene edits invalidate them. The live scene texture remains independent. Editor
`SceneView` opts out of updates while its window is inactive; its coordinator
suspends the complete preview runtime (including its render subworld) in the
host's automatic frame loop and resumes the same runtime on activation. It stays
registered for ACP/MCP discovery, inspection and explicit updates. The game keeps
the default background-update behavior. Native Debug validation confirmed a
right-button camera rotation updates both the scene and annotations, and that
the scene and annotations resume correctly after switching between the editor and the
native game window. The initial detach-based implementation was replaced to
preserve tooling access while the editor is inactive.

Focused validation passed 33 editor tests covering retained annotations, local
presentation invalidation, preview suspension/resumption, authored environment,
lazy hierarchy/file-tree selection, stable play inspection and gizmo interaction.
A fully started Run activity keeps its progress indicator static; unfinished
operations still animate. This avoids continuously redrawing the editor while
the game is running. Another 58 AdaUI tests cover
caption stability/regions, environment propagation, lazy stacks and offscreen
input/lifecycle behavior, including both inactive-update policies. These runs do
not establish display FPS. Broader headless rendering suites still encounter
the existing combined-sampler GLSL compilation failure; native D3D12 rendering
was exercised separately.

Stopping the background scene by itself recorded 21.49 FPS in the game and the
editor's separate native swapchain, with game p95/p99 63.58/65.79 ms. A bounded
CPU capture still measured repeated editor UI drawing/tessellation and natural
sorting of the live entity list. The project navigator now mounts only visible
rows, and the play entity picker preserves its sorted inventory between unchanged
refreshes while continuing to refresh selected component values.

The WebGPU pipeline's bind-group cache previously cleared every entry after
512 distinct bindings. A large scene multiplies material bindings across buffered
uniforms and shadow cascades, so that limit can repeatedly discard the active
working set. Its limit is now 8192, with a bounded FIFO ring that evicts one entry
on overflow rather than discarding unrelated bindings. Cached owners remain
retained to prevent resource identity reuse; eviction releases them. The cache
tests include capacity overflow, failed creation, ring wraparound, independent
copies and a 539 Ãƒâ€” 3 Ãƒâ€” 3 binding working set.

The main 3D pass also uses a per-camera ring of view-uniform buffers. Inline
camera bytes allocated a fresh WebGPU buffer on every pass, changing the resource
identity in every material's bind-group key each frame. Reusing the buffered
uniforms preserves those keys while uploading the current matrices, including
temporal jitter. Tests read back the uploaded matrices, verify the in-flight
buffer count and check that different cameras and removed views keep independent
buffer lifetimes. The six binding-cache tests passed, and the native Windows
`script/validate_webgpu.sh` run passed seven tests, including fresh Tint
conversion and GPU-pixel checks, with the pinned Dawn backend and Swift 6.3.1.

The same buffering is used for UI projections, independently per source camera.
Previously every UI pass allocated a new inline uniform buffer, invalidating the
binding key of retained UI draws even when their geometry and textures were
unchanged. The UI regression test uploads changing projections, reads them back,
and checks reuse, camera isolation and pruning. Directional-shadow traces now
separate list preparation (`Render3D.ShadowPrepare`) from command encoding
(`Render3D.ShadowEncode`) for further CPU diagnosis.

Before the UI-projection change, `garden-buffered-game-clean.csv` recorded
31.42 present/display FPS in each native window over 30 seconds (game present
p95/p99 40.83/46.62 ms, worst 81.00 ms). Continuous tracing was explicitly
disabled; no compiler ran during that capture. Game GPU busy time averaged
5.54 ms. A separate 15-second diagnostic capture after minimizing/restoring
the editor geometry recorded 35.48 FPS; it is not a comparison at the same
editor size. These are intermediate results and do not satisfy the 60 FPS goal.

Keep detailed CPU captures short: their JSONL recording/decoding changes timing.
Five-second detailed captures produced large in-memory results on this machine;
they are excluded from the display-FPS results above.

These captures establish performance for the measured Studio workloads on this
machine. They do not establish a minimum FPS for arbitrary user scenes or hardware.

## Window demand and stability validation (2026-10-15)

UI window cameras now opt into presentation on demand. A completed scene texture
requests presentation separately from UI geometry invalidation; an unchanged
inactive editor does not need another swapchain image. Ordinary scene cameras
and windows owned by an embedded runtime retain continuous presentation. Windows
frame pacing checks the actual visible windows so an active game does not inherit
the inactive editor's idle sleep.

A pending redraw survives unsuccessful drawable acquisition, including the
temporary skips during WebGPU surface resizing. The request is acknowledged when
acquisition succeeds, and requests for closed windows are discarded. Native
startup validation also caught an ECS resource-query defect: `Res<T?>` constructed
through `Extract` used a different lookup from subsequent updates and trapped
even when the wrapped resource existed. Construction now uses `getFromWorld`,
matching update semantics, with absent/present/replaced/removed resource tests.

PBR material parameters share immutable buffers by value; material changes select
a new buffer without overwriting data referenced by earlier draws. The WebGPU
encoder skips unchanged resource bindings while rebinding retained resources on
pipeline changes. Tests exercise changed offsets, textures, samplers and pipeline
layouts using actual D3D12 pixels, as well as in-flight material-buffer contents.

`script/validate_webgpu.sh` passed 26 tests in nine suites on the RTX 4070 with
Swift 6.3.1 and the pinned Dawn/Tint toolchain. A separate focused AdaUI run passed
65 tests covering offscreen viewports, captions, environment propagation and lazy
stacks. The broader UI suite remains unverified: existing navigation/animation
test compilation errors and the headless combined-sampler text-shader failure
prevent a clean full-suite run. These limitations are separate from the focused
GPU and UI results.

The first native build of these changes measured 51.89 displayed FPS in the
maximized 2560 Ãƒâ€” 1032 editor and 61.60 displayed FPS in the 1100 Ãƒâ€” 800 game
window, with the editor inactive. Each PresentMon capture lasted 30 seconds;
tracing was disabled and no compiler ran. Present p99 was 22.02 ms and 18.99 ms,
respectively (`stability-editor-after.csv`, `stability-game-after.csv`). Restoring
the game after minimizing/maximizing retained rendering and keyboard input;
returning to the editor measured 51.28 displayed FPS.

These are intermediate results: the editor's private committed memory continued
growing toward 8.2 GB despite a working set below 1 GB. Inline uniform bytes create
a unique GPU buffer per call; retaining their bind groups in the long-lived
pipeline cache cannot provide cross-frame hits and holds the associated native
allocations. Bind groups containing an inline uniform now bypass that cache.
Buffered uniforms retain normal caching. The GPU regression test repeatedly draws
inline constants, verifies the pipeline cache does not grow, and checks the
resulting pixels together with the reusable-buffer path.

Final native validation, with the inline-buffer cache fix and the same scene,
window sizes, tracing state and 30-second capture duration:

| Workload | Display FPS | Present p99 | Display p99 | Working set at capture end |
| --- | ---: | ---: | ---: | ---: |
| Maximized editor | 52.37 | 21.37 ms | 24.15 ms | 401 MB |
| Game, editor inactive | 62.83 | 18.74 ms | 24.01 ms | 461 MB |

The editor's 120-second memory sample stayed between 1.1399 and 1.1438 GB of
private committed memory, without the previous linear growth. During the game
capture private bytes stayed near 1.609 GB. Working set and private committed
memory measure different things; the table is not a claim of total GPU memory
usage or a long-duration leak test. The captures are `stability-final-editor.csv`
and `stability-final-game.csv`, with process/compiler metadata alongside them and
five-second memory samples in `stability-final-editor.memory.csv`. No compiler
ran during these final FPS captures. These results still do not establish a
minimum of 60 FPS for the editor.

Subsequent animation validation found that the game captures above used a frozen
robot pose: scene navigation copied entities into the runtime world without
remapping model-root references. They are not a baseline for the fully animated
game workload. See the animation validation below for the corrected build.

The final Release executable was packaged as
`dist/AdaStudio-stability-2026-10-15-windows-x86_64.zip`; relocation smoke checks
passed. Its executable matches the final build after the packaging script's
normal PE subsystem conversion. The original `Editor/Package.resolved` contents
were preserved after validation.

## Scene animation transfer validation (2026-10-15)

`SceneNavigator` now remaps model-node, skin and model-source root references
after copying the complete scene hierarchy. Copied skins retain their current
pose and receive a separate GPU palette identity. Scene replacement also declares
exclusive world access so it cannot invalidate component pointers being traversed
by another system.

The regression test with the actual GardenRobot model passed when instantiated
directly but failed after navigation before the fix: the playback clock and pose
advanced while `UpperLeg.L` remained at its rest transform. The corrected path
passes. All 15 AdaScene tests in five suites passed in the focused validation
package, including autoplay, controlled playback, joint transforms, skin palettes,
pause, reload, preservation of a paused pose, source-scene independence and
existing scene lifecycle tests.

The Release package was exercised through the native Run window on Windows/D3D12.
Both robots changed joint transforms over time; keyboard-driven walking, running
and jumping visibly changed the controlled robot's pose. A clean 30-second
PresentMon capture with the editor inactive measured 60.33 displayed FPS,
19.05 ms present p99 and 23.72 ms display p99 (`animation-game-first.csv`). No
compiler or detailed CPU recording ran during this capture.

That measurement followed closing an orphaned blank launcher window. Opening a
project while Studio was unfocused left `activeWindow` empty, so the launcher's
close call had no target. Keeping that extra window open measured roughly
17Ã¢â‚¬â€œ18 FPS in the overlay; closing it restored roughly 60 FPS. Project opening now
falls back to the previous primary window when there is no active window.

An extended native run also produced a Swift trap in the AdaScript bridge. The
Windows minidump identified a failed conversion of the query iterator receiver
to `AnnotatedGravityQueryBridge`. Callback setup held newly allocated `GSValue`s
only in Swift while `setStoredProperty` allocated its lookup key; these temporary
values are invisible to the VM collector. Setup now suspends collection while
binding queries, resources and events, and resumes it before user code runs.
This closes that unrooted allocation interval without disabling normal collection.

The focused validation package passed 29 tests in nine suites, including 50,000
script updates with varying temporary allocations, two queries and an Input
resource. The test checks all 100,000 component increments, valid input access
and restored collection state. The initial simpler stress workload did not
reproduce the native trap; the minidump and allocation lifetime analysis motivated
this guard. This is bounded validation, not proof that every long-running script
is crash-free. Logs are `animation-gc-after.log`, `animation-crash-registers.log`
and `animation-crash-symbols.log` under `.build-tools/performance`.

The final packaged build automatically closed the unfocused launcher and was
exercised again in the native game window, including jumping. Its clean
30-second capture measured 59.63 displayed FPS, 19.47 ms present p99 and
23.97 ms display p99 (`animation-stability-game.csv`). Private committed memory
was 1.602Ã¢â‚¬â€œ1.603 GB during the capture; no compiler or tracing session was active.
The game window was 1100 Ãƒâ€” 800, with the maximized editor inactive.
The subsequent 120-second memory sample stayed within 1.604Ã¢â‚¬â€œ1.608 GB of private
committed memory (24 samples, five-second intervals). The final process remained
alive and the native game remained running after these checks.

Release build and relocation/tool smoke checks passed for
`dist/AdaStudio-animation-stability-2026-10-15-windows-x86_64.zip` (SHA-256
`c71078019d124e4eeaae03f0f9a1027bd989eee5a01703241e76e9b668fe8e4a`).
The original `Editor/Package.resolved` contents were restored after validation.

## Authored lighting parity (2026-10-15)

The Skeletal Garden scene had SSR explicitly disabled and `Studio.ibl` assigned
at intensity 0.5. Before the viewport parity change, the editor instead used its
default procedural sky, no IBL asset, and enabled SSR. Copying the authored camera
environment into the editor exposed the game's brighter appearance in both views.
The current composite shader also skips its SSR path when baked IBL is present;
enabling the scene's SSR checkbox alone would not restore that previous preview.

Restored the previous preview environment in the project's
`Assets/Scenes/Main.ascn`: explicit default procedural sky, enabled SSR, and no
`Studio.ibl` override. The IBL asset remains available in the project. Existing
SSAO, FXAA, directional/local shadows and visibility settings are retained. This
is a scene correction, with no new renderer binary or shader modification.
The edit went through scene history and Save; comparison of parsed YAML confirmed
that only camera `garden-0538`'s `Environment3D` changed among all 539 entities.
The original scene is backed up as `.build-tools/performance/Main.before-lighting.ascn`.

Native Run was restarted from the saved scene. Both its output and the maximized
editor visibly restored the darker landscape, colored local lighting and glossy
reflections. Separate 30-second PresentMon captures measured 59.84 displayed FPS
in the 1100 x 800 game window (editor inactive) and 51.74 FPS in the maximized
editor (game stopped). Present p99 was 19.22 ms / 22.21 ms and display p99 was
23.92 ms / 24.35 ms respectively. Captures and compiler metadata are
`lighting-restored-game.*` and `lighting-restored-editor.*` under
`.build-tools/performance`; neither capture overlapped a build. These measurements
supersede the earlier game captures for assessing the requested lighting quality;
they do not establish 60 FPS for the editor or for simultaneous foreground views.

## Windows background tool windows (2026-10-15)

Tint inherited the default Windows console policy. When launched by the GUI
release executable without a parent console, each shader compilation could
create a transient console window. The renderer now passes `CREATE_NO_WINDOW`
and a hidden startup window to Swift Subprocess. Shader output and errors still
travel through captured pipes.

Studio's existing native ACP process launcher is now shared by its build/tool
runner, Swift toolchain lookup and SourceKit-LSP. It uses `CREATE_NO_WINDOW`,
UTF-16 arguments/environment and explicitly inherited stdio handles. ACP and LSP
keep job-based process-tree ownership; ordinary commands retain their previous
direct-process cancellation semantics so services such as adb can persist.
The tool runner drains stdout/stderr concurrently, retains split UTF-8 output,
and waits for termination after cancellation.

An isolated Swift Testing package compiled the actual five Windows tool source
files and passed five subprocess tests: `GetConsoleWindow() == 0`, argument/cwd/
environment preservation, large stderr and split UTF-8 output, cancellation,
missing-tool errors, and bidirectional supervised stdio. The suite is checked in
as `EditorWindowsBackgroundProcessTests`; its execution log is
`.build-tools/performance/no-console-tools-tests.log`. This was focused validation,
not the full editor test suite.

`script/validate_webgpu.sh` also passed all 26 tests in nine suites, including
fresh Tint SPIR-V conversion and real D3D12 GPU pixel checks on RTX 4070 with the
installed Swift 6.3.1 toolchain. Its log is
`.build-tools/performance/no-console-webgpu-validation.log`.
