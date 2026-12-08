# Playground frame drops after repeated sprinting and jumping

- **Result**: in-contract
- **Reported** 2026-12-07

On the real local Player with merged grid and sun shadows disabled, the
sprint-and-jump replay starts at roughly 60 canvas submissions per second.
Late samples drop to roughly 45–48 while browser callbacks remain at 60 Hz.
The 90-second sample has eight intervals over 70 ms. Buffer and texture
creation counts do not show progressive growth across those windows.

## Follow-up

With directional shadows restored on one 256-pixel map, the final local
build held approximately 59–60 canvas submissions per second through the
56-second sample. At the 64-second sample it recorded 26.7 FPS, a 98.5 ms
95th-percentile frame interval, and 36 intervals longer than 70 ms. The
browser animation callback rate was still 60 Hz. The same setup in a new
session with no movement, jumps, or orbit averaged 59.6 FPS through 65
seconds and fell to 40.2 FPS in the 73-second sample, with 15 intervals
longer than 70 ms. This also reproduces without controller input.

A scratch WebGPU test removed staging buffer allocations from uploads. The
late slowdown still occurred, including a low-rate idle window with no new
buffers. Scheduling the retirement flush with the browser task scheduler
also reproduced the slowdown. A staged change that kept one skipped browser
animation callback achieved 41.4 FPS under a forced presentation delay,
compared with 41.3 FPS in the control. Its longer run still showed the late
slowdown. These experiments were not shipped.

The shadow, turn, and FPS badge changes are available in the local preview.
Raw measurements are in the local `jump-soak-*.json` reports.

## Browser GPU timestamp follow-up

An instrumented Windows Chromium replay counted completed game frames from the
same callback used by the debug badge and sampled WebGPU render passes with
timestamp queries. Completed game frames fell to 33–37 per second after the
first minute. In 36 early sample groups (canvas submissions 400–2,000) and
25 late sample groups (2,600–3,700), the sums of hardware render-pass durations
had medians of 3.77 ms and 2.62 ms. The 95th percentile of asynchronous
query-read completion time rose from 11.4 ms to 17.5 ms. The timestamps measure
only the sampled GPU render passes. A simple standalone WebGPU clear-and-copy
control stayed at 60 FPS through 90 seconds.

A local change to the WebGPU submission limit from 16 to 32 still reproduced
36.5 completed game frames per second in the window ending at 66 seconds. The
same experiment recovered to 51–54 later in the run. With a SAGA diagnostic
build that admitted the next submission when the canvas copy entered the queue,
the 66–102 second windows sustained 50–56 game frames per second. It still
fell to 22–24 by 120 seconds. Adding a bounded bind-group cache brought no
further improvement. The experiments were isolated from the local player.

A standalone WebGPU workload that drew and composited nine full-screen passes
per frame held approximately 60 FPS through 135 seconds. A separate game replay
started Chromium with eager GPU information collection. It still fell to
25.5 FPS around 126 seconds of game time (152 seconds after browser launch),
and then to 18.9 FPS. Moving that startup work did not eliminate the later
slowdown in this run.

## Offscreen scene frame lifecycle

The viewport trace distinguishes reserving a target, completing its rendering,
and publishing the result to the viewport. In an early eight-second window,
60 render targets per second completed and 58.6 per second were published. In
the first slow window, these rates were 46.1 and 38.0. The 95th percentile from
target update to completion rose from 15 ms to 163 ms. Several late sampled
groups spent about 30 ms between their first and last GPU pass. JavaScript took
about as long to submit the corresponding command buffers, while the sum of
their measured pass times stayed under 5 ms at the 95th percentile in that
window. These observations distinguish delayed submission and completion from
the viewport's coalescing of already completed frames.

A local Player build paired the early SAGA admission experiment with the
existing ordered completed-frame queue and five frames in flight. It produced
59.9–60.1 game frames per second in the windows ending at 13–47 seconds, with
99th-percentile frame intervals near 17 ms. At 56–109 seconds it delivered
53–60 game frames per second. It still fell to 26.1 in the 128-second window.
The ordered queue improves delivery when completed frames are available. The
later shortage of completed frames still needs a fix.

Reusing a packed WebGPU upload buffer left the late slowdown in place. The
128-second window still delivered 25.6 game frames per second. Collecting
command-buffer retirement into fewer GPU completion waits also reproduced the
slowdown, reaching 23.5 FPS around 129 seconds. Both experiments used the
ordered-queue diagnostic build.

## Browser callback lifetime

The ordered-frame experiment using unmodified SAGA also slowed after a
minute and briefly fell below 15 FPS after two minutes. Moving WebGPU into
a dedicated worker reproduced both slow periods on a copy of the same
project. During the second period the renderer kept a CPU thread mostly
occupied while GPU utilization fell.

Chromium traces show that the game renderer's microtask checkpoints grow
from 1.1 seconds to over 5.5 seconds per sampled window of roughly 9 seconds.
The WebGPU host's texture count remains at 20, its pipeline count at 86,
and the Swift heap at 154 MiB. Live JavaScriptKit references grow from 9,653
to 179,967 in the 184-second replay. The first 30 seconds retain 33,218
additional references during 15,094 SAGA submissions.

The retained callback creation sites identify three sources. JavaScriptKit
creates separate one-shot handlers for Promise fulfillment and rejection,
and only the invoked branch releases its callback. The SAGA admission
callback and browser animation-frame callback use ordinary `JSClosure`,
whose `release()` is a no-op in the pinned WeakRef-enabled implementation.
The Swift registry keeps their JavaScript functions reachable. The repair
should use one shared one-shot callback per Promise and bound outcome
arguments, use one-shot admission callbacks with cleanup when admission is
skipped, and release browser frame callbacks on execution or cancellation.
