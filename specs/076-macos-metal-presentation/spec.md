# Reduce synchronized Metal window backpressure

- **Status**: Original implementation shipped in #330. The native drawable follow-up has been approved.
- **Issue**: [Ada #321](https://github.com/AdaEngine/Ada/issues/321)
- **Companion**: [SAGA #20](https://github.com/AdaEngine/SAGA/issues/20)
- **Baseline**: Ada `fc9038bab` and SAGA `059599562`. The latter is both Ada's current pin and SAGA's current main revision at intake.

## User scenarios

- A macOS player using the default synchronized presentation mode can render the next frame when a separate backbuffer is available. The submitted frames reach presentation in order, and pressure from slow display or rendering stays bounded.
- When the user resizes, minimizes, restores, or closes a window during rendering, the renderer either presents a valid frame for that surface generation or retires it safely. One busy or closing window cannot leave another waiting for an Ada backbuffer.
- A maintainer can attribute a frame gap to Ada backbuffer acquisition, the SAGA presentation queue, native drawable acquisition, GPU execution, or actual display pacing. Each timestamp has an explicit meaning.

## Current behavior

Synchronized macOS windows keep one Ada backbuffer. `CreateWindowSurfaces` awaits `pacePendingPresentation()` before taking the next drawable, after the simulation work that already overlaps the previous frame. Ada releases the backbuffer when its presentation ticket retires. SAGA's Metal backend admits later command lists after a present is committed, while a device-wide pending-presentation gate serializes another present until the current one retires. Ticket retirement and the display's presented callback describe different events.

## Pilot baseline

On an Apple M3 Pro, a 1280 × 720 window submitted alternating solid colors after a fixed 2 ms delay per frame. Two runs of each existing mode used 30 warm-up frames and 120 acquisition samples per run. The stopwatch includes the wait at `pacePendingPresentation()` and the subsequent drawable acquisition.

| Existing mode | Median acquisition wait across runs | p95 acquisition wait across runs |
| --- | ---: | ---: |
| `synchronized` | 0.78–1.06 ms | 2.67–18.05 ms |
| `synchronizedLatest` | 0.13–0.50 ms | 6.14–18.77 ms |

Both modes acquired all sampled drawables. Per-run display callbacks numbered 146–148 for 150 submissions, which does not establish a drop rate. The simple workload and variation between passes make this a baseline investigation. The paired acceptance runs must include a loaded scene and distinguish Ada wait time from Metal and display pacing.

## Proposed contract

- Bound each synchronized macOS window to two Ada color backbuffers. Reuse an attachment only after its previous presentation source read is retired. Allow rendering into the spare while the previous frame is outstanding. Apply backpressure when both slots are occupied, without spinning.
- Preserve FIFO presentation in synchronized mode. Keep at most one older frame ahead of the frame being prepared, and define the wait at the point that actually needs ownership. Keep existing behavior for synchronized-latest, other renderers, offscreen cameras, and idle on-demand windows.
- Treat acquired, submitted, and retired attachments as distinct ownership states. A frame that never reaches presentation returns its reservation. Resize invalidates the old generation for future acquisition while in-flight resources stay alive through retirement. Closing wakes waiters, disallows new acquisitions, and removes the surface after pending work releases it.
- Treat a SAGA-side change as a separately measured candidate. Its ordering and surface lifetime guarantees need to be established at SAGA's boundary before Ada integrates it. The Ada change can ship on the pinned SAGA revision if it meets the acceptance criteria on its own.

## Measurement and acceptance

- Use the same Mac, display refresh rate, scene, physical framebuffer size, render quality, and synchronized mode in every paired comparison. Measure steady state after warm-up across repeated runs of a lightweight window scene and a GPU-loaded scene. Retain the trace, workload configuration, and sample counts.
- Compare the current baseline and the Ada-only candidate. For SAGA #20 compare the same baseline with a SAGA-only candidate and with both changes when a candidate exists. Attribute wait time at Ada acquisition and at SAGA presentation, then measure frame intervals, CPU/GPU overlap, displayed frames, missed requests, and input-to-display latency using consistently defined timestamps.
- The Ada candidate must reduce the measured acquisition wait for the lightweight scene. Its median acquisition wait should be at most half the baseline in the steady-state paired runs. Both workloads must preserve displayed cadence and frame ordering. Reject a sustained added display interval of input latency or a larger p95 input-to-display latency beyond measured run-to-run variance. Display refresh still bounds delivery.
- Exercise normal acquisition, both slots occupied, a frame abandoned before submit, retirements with an outstanding waiter, resize, close, temporary drawable unavailability, and independent windows. Verify same-frame scene and overlay pixels with a real macOS Metal window.
- At BGRA8, the maximum incremental color allocation is one physical window-sized attachment per eligible window. Two windows allocate independently. Verify that retirement and resize release earlier generations after their last outstanding use.

## User documentation

Update [Windowing and input](../../Sources/AdaEngine/AdaEngine.docc/Articles/Developers/WindowingAndInput.md) to explain bounded synchronized macOS presentation, its ownership and latency trade-off, and the distinction from synchronized-latest. Keep the existing guide navigation and verify the corresponding offline Studio catalog entry.

## Follow-up after the SAGA worker acquisition update

The SAGA revision integrated by Ada #332 acquires native Metal drawables on a worker. With two native drawables, the paired macOS probe reproduced Ada-side acquisition waits even with two Ada backbuffers. With three native drawables, the same worker path reduced the median Ada acquisition wait from 5.10 ms to 0.03 ms in the lightweight display-linked fixture. The 8- and 96-sprite scene fixtures also improved event-delivery-to-display p95 while the main-actor heartbeat remained near 3 ms. These measurements use synthetic AppKit input and native display timestamps.

For macOS `.synchronized` windows, keep two FIFO Ada color backbuffers and configure three native drawables on the attached `CAMetalLayer`. Acquire the native drawable on SAGA's worker. The two Ada leases, bounded device queue, and native drawable pool represent distinct ownership constraints. The extra system drawable can require about 3.5 MiB of raw BGRA8 storage at 1280 × 720 before driver overhead. `.synchronizedLatest` and the other Apple platforms use their existing surface configuration.

Validate the layer limit through the actual backend, across resize and after surface retirement restores the host setting. Exercise two visible Metal windows with repeated rendering, resize one while frames are pending, close it while work is outstanding, and verify that the other keeps presenting. Check prior color and layer teardown with the existing Metal test suites. Document this follow-up in the SAGA Metal section of the online engine tooling guide and in the durable SAGA design.
