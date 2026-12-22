# Feature Specification for the Mado Platform Migration

- **Feature Branch** `codex/mado-platform`
- **Created** 2026-12-06
- **Status** Draft
- **Input** Move AdaEngine windowing and event handling to Mado in an isolated worktree. Use Bevy's winit integration as a reference and improve Mado where the integration requires it.

## User Scenarios & Testing

### User Story 1 — Run AdaEngine and Ada Studio on desktop (P1)

A Windows or Linux user launches an existing game or Ada Studio, renders a frame, and uses the same window and input controls. This proves the migration works at the entry points used by existing projects.

**Independent test** Build and run an ordinary Ada `App` and the installed Studio distribution on Windows and Linux.

1. Given an existing app, when the user opens, resizes, moves, minimizes, restores, and closes its window, the engine handles each transition and the rendered content matches the current drawable size.
2. Given two windows opened by an app, when the user clicks, types, or closes one, the corresponding window receives the action. Closing the final window follows the app's selected close behavior.
3. Given Studio on Windows, when the user operates its title bar, drags the window across mixed-DPI displays, drops a file, or uses captured mouse input in Play, those interactions retain their existing behavior.
4. Given Linux running X11 or native Wayland, when the user starts Studio and runs the same scene, the renderer presents through the selected display backend. An explicit X11 run also works in a Wayland session with XWayland available.

### User Story 2 — Keep input and redraw responsive (P1)

A game author can use continuous simulation and an editor user can use on-demand rendering. Both modes react promptly to window and input events.

**Independent test** Run the same scene with each existing pacing policy and inspect frame and input traces.

1. Given a continuous scene, when input and redraw events arrive for multiple windows, the app advances one frame at a time and presents eligible windows without advancing the simulation separately per window.
2. Given an idle on-demand window, when input, resize, a timer, or an explicit redraw wakes it, it displays the requested change. An idle window does not produce a stream of redundant frames.
3. Given a focused text field and a game bound to physical keys, when a user types in a different layout or composes text with an IME, text arrives once with the expected composition behavior and physical bindings still work. Held input clears when focus is lost.

### User Story 3 — Run an existing Android or browser export (P2)

A project author can build and run the same project with the existing export workflows.

**Independent test** Install an APK produced by the Android packaging flow and serve the emitted Web Player bundle over HTTP. Exercise Studio Web through its normal host as well.

1. Given a running Android app, when backgrounding or rotation replaces its native surface, rendering stops using the old surface and resumes on the new one. Touch, software keyboard input, and Back follow existing behavior.
2. Given a web export inside its existing host, when the canvas mounts, resizes, enters or exits pointer lock, or is removed, rendering and input follow that canvas. The same browser shortcuts, text entry, and file-drop behavior remain available where already supported.

### Edge Cases

- Events for a destroyed window cannot mutate a new window. A native close request and a programmatic close release resources once.
- A window may start hidden, report zero drawable size, or become occluded. Updates required by application policy still run, and presentation resumes when a drawable becomes available.
- A scale change can arrive with a resize. Layout and render size use the same current scale without double-converting pointer or IME coordinates.
- Renderer creation failure leaves no orphaned native window. A failed initialization identifies the backend and reports the cause.
- Android can deliver repeated surface notifications. Web can detach and reattach a canvas. In-flight draws must respect the lifetime of the surface they reference.
- Wayland compositor capabilities vary. Optional operations such as absolute placement or pointer constraints follow the compositor's advertised capabilities.

## Requirements

### Functional Requirements

- **FR-001** Existing standalone apps and Studio use Mado by default for window creation and input dispatch on Windows, Linux, Android, and Web. Linux supports X11 and Wayland. Existing application and window APIs continue to compile and retain their semantics.
- **FR-002** Lifecycle, input and window events reach the correct app and window. Existing keyboard, modifiers, repeat, pointer, scroll, capture, touch, text and IME behavior is preserved on applicable platforms. Clipboard, file drop, native window controls and display behavior used by Studio retain their supported interactions.
- **FR-003** The app's frame policies govern simulation and redraw. Event bursts coalesce redraw work, wake-ups scheduled before a wait are honored, updates do not overlap, and idle waiting leaves the UI responsive.
- **FR-004** Native handles bridge to the existing renderer for creation, resize, presentation and teardown. Wayland presentation observes compositor pacing. Android surface replacement and browser canvas removal release the corresponding rendering resources safely.
- **FR-005** The existing Android entry point and the browser export hosts continue to package and launch apps. Each platform has one owner of native input and window events. The browser continues to mount canvases in the correct host element and preserve SAGA WebGPU access.
- **FR-006** Apple AppKit, UIKit, visionOS and embeddable hosts retain their current lifecycle and build coverage. Headless tools continue to run without connecting to a display.
- **FR-007** Mado compatibility work ships as reusable Swift APIs or backend fixes in the Mado repository with focused verification. AdaEngine consumes a fixed revision that can be resolved on a clean checkout and CI.

### Key Entities

- **Application event loop** Receives platform lifecycle and device events and determines when the host can create surfaces, dispatch work, or wait.
- **Window registration** Associates an Ada window with a Mado window ID, current focus and scale, and a lifetime for the renderer-facing surface.
- **Frame scheduling state** Tracks pending redraws, the next application deadline, and whether an Ada app update is in flight.

## Success Criteria

### Measurable Outcomes

- **SC-001** An existing game and Studio render and complete the desktop window and input smoke scenarios on Windows, Linux X11, and Linux Wayland without project source changes.
- **SC-002** A trace with two active windows, a burst of input, and idle on-demand operation shows zero overlapping app updates and zero idle frame submissions after pending work drains. Input wakes rendering without waiting for an unrelated event.
- **SC-003** APK and WASM artifacts produced by the existing commands pass the applicable lifecycle, input and presentation scenarios with the real Android and browser hosts.
- **SC-004** Swapping, closing, and reopening surfaces produces zero stale-handle use or duplicate teardown in focused regression checks. Builds exercise the unchanged Apple and headless entry points.

## Assumptions

- Deliver Windows and Linux first inside this migration, followed by Android and Web before closing the work item. Use Windows Studio as the first interactive parity check.
- Apple support is covered by build and compatibility verification. Porting Apple hosts would require adding Apple windowing to Mado, which the inspected Mado revision does not provide.
- The standalone app path is the migration boundary. Existing embedding entry points continue to run under their host's window and lifecycle APIs.

## AdaEngine Design

- The baseline is Mado revision `e5d6e0d897a93174a3cebba26cfe5f9240372d04`. Mado owns native event delivery, window objects and the native surface handles it exposes. `AdaPlatform` owns the window registry, backend selection and translation to `AdaApp`, `AdaInput` and `AdaUI`. `AdaApp` owns the async update and its pacing policy. `AdaRender` owns SAGA surface creation, presentation and renderer-side leases. Keep Mado out of public game APIs.
- Follow Bevy's use of a stable window-ID map, lifecycle-gated window creation, event batching and deadline-driven redraw. Adapt the runner to Mado's synchronous callbacks and Ada's async main-actor update. Desktop needs a suspending wake and deadline mechanism compatible with the main actor. Android and Web use their host-driven event sources. A blocking callback or a second continuously running event loop would break those ownership and scheduling requirements. [Bevy runner](https://github.com/bevyengine/bevy/blob/76295a0d268e5a72079e4c2d7ba7db18bcf259ff/crates/bevy_winit/src/state.rs) · [Bevy window registry](https://github.com/bevyengine/bevy/blob/76295a0d268e5a72079e4c2d7ba7db18bcf259ff/crates/bevy_winit/src/winit_windows.rs)
- Ada's current Linux presentation adapter handles Xlib. Add the renderer-facing Wayland surface bridge and verify the corresponding SAGA revision and runtime support. Linux display selection must account for both Mado and renderer capability. If native Wayland initializes without a usable surface, a single, reported X11 fallback is allowed when XWayland is available. An explicit backend selection reports initialization failure for that backend.
- Preserve Studio's Windows non-client hit testing and mixed-DPI behavior through a narrow supported native integration. Integrate Android's activity, input and surface callbacks with the existing executor and packaging, and integrate the Web event source with the existing JavaScriptKit/WASI host and canvas registry. Establish which Mado hooks those hosts need before choosing their implementation.
- Use the existing renderer and window API in a minimal app that opens a window, renders, receives input, and exits. Document how to run it and existing Studio on Windows and Linux, verify native Wayland versus X11, and describe Android and Web behavior and backend limitations. Author `Sources/AdaEngine/AdaEngine.docc/Articles/Developers/WindowingAndInput.md` and link it from the `Guides` group in `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`. Build the example, exercise the supported runtime paths, and build DocC with navigation validation.
