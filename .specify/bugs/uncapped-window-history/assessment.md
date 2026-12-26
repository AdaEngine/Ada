# Bug Assessment: Temporal effects reset when a Vulkan backbuffer is busy

- **Slug**: uncapped-window-history
- **Created**: 2026-12-26
- **Source**: pasted text
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Report

During the Zerg Rush Core3D migration, camera motion blur appeared to have no effect on a continuously moving camera. Reprojection also lost its previous frame when the renderer ran ahead of the Windows Vulkan presentation queue.

## Symptom

With an immediate swapchain and a single main window, many prepare cycles have no drawable even though the window is valid and continuously rendering. The motion pass sees a gap in its render ticks and correctly treats the next image as a cut. Object and camera velocities drop to zero. A faster simulation can make the problem worse.

## Reproduction

1. On Windows select uncapped presentation, an immediate Vulkan swapchain and an unpaced DefaultAppWindow. Enable the render-world pipeline, a Main3D camera and motion blur.
2. Run a fixed angular displacement for each update. Compare the number of scene updates with the number reaching the final color node after warmup. Repeat with zero, light and long shutter angles.
3. For an isolated test, keep two SAGA window presentations pending while the surface system prepares the next frame. Complete only the older presentation. The resulting drawable should be available on that same preparation.
4. Check that synchronized, embedded and multiple windows do not start waiting on this path.

## Suspected Code Paths

- Sources/AdaRender/RenderWorldPlugin.swift acquires window drawables on the prepare scheduler.
- Sources/AdaRender/Backends/SAGA/SAGAWindow.swift limits the presentation depth and provides an asynchronous capacity wait.
- Sources/AdaPlatform/Windows/WindowsApplication.swift paces an active display-synchronized window separately from the render-world preparation step.

## Root Cause Hypothesis

High confidence. Two outstanding presentations make currentBackbuffer return nil. The world still advances and feeds a frame without a target to the temporal systems. A comparison build waiting at acquisition restored a one-to-one relationship between updates and submitted color frames after warmup and produced progressively softer moving scenery as the shutter angle increased.

## Proposed Remediation

For a standalone Windows player with a single uncapped primary SAGA window, wait for presentation capacity immediately before acquiring the drawable. Reuse the existing waiter so one outstanding present can overlap rendering, completion and retirement wake the wait, and unavailable drawables still take the existing recovery path. Leave timing and history invalidation on deliberate cuts alone.

**Files likely to change**

- Sources/AdaRender/RenderWorldPlugin.swift
- Tests/AdaRenderTests/SAGACommandCompletionTests.swift

**Tests to add or update**

Exercise the prepare scheduler with the existing held SAGA backend, two real submission tickets, and a private render-window list. Check the first newly available slot and preserve nonblocking behavior for other window arrangements. Repeat the Windows turn, weapon, temporal scaling and combat tests.

## Risks & Considerations

The primary rendering loop must not block a secondary window or an embedded renderer. A retired surface must unblock pending work. Avoid spin waits, fixed frame limits, additional GPU synchronization or relaxing the temporal-history contract. This is a scheduling fix with no new public API or asset format.

## Open Questions

None.
