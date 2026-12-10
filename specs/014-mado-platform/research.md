# Mado integration research

## Desktop event ownership

Mado already has reusable thread-confined event loops on Windows and Linux. A desktop host can block on those loops' native wake mechanisms on the owning thread. Commands and value events can cross between that thread and Ada's main actor. Ada will keep a single async update driver that consumes event batches and frame deadlines. This lets platform input continue during async simulation or GPU work and during Win32's modal message handling.

Windows Studio already uses a dedicated HWND thread, extended client title bars, native dialogs, and custom OLE drop targets. Mado's queue message hook only intercepts messages fetched by the loop. Synchronous window procedure messages such as `WM_NCHITTEST` and `WM_NCCALCSIZE` need a typed native window integration. Preserve native drop target and dialog integration through the owner thread.

Linux's pinned SAGA revision already supports both Xlib and Wayland Vulkan targets. Ada currently bridges Xlib only. Both native handle types are borrowed from Mado. Surface retirement must run before native window destruction and event loop exit. Wayland should request a frame callback for a real drawable about to be presented, after the compositor configures the surface.

## Hosted platforms

Android's existing C activity setup and Swift looper executor remain the bootstrap. Mado's demo host currently takes over activity callbacks, input queues and its own Java IME bridge. Integrate Mado surface and input handling with the existing activity and adapter callbacks for platform services. Forward the compatible touch, back, text and safe-area data and preserve frame callbacks driven by the host. Distinguish Mado's private Android C module from AdaEngine's existing one in the same graph.

Mado's browser demo combines WASI instantiation, DOM/window operations and canvas management. Adapt the DOM host so its import table and export bindings plug into Ada's existing JavaScriptKit/WASI loader. Feed the exact host canvas into the SAGA browser surface and exercise focus, composition, pointer lock and file drop through one input source.

## Packages

Use a local Mado source override for coordinated development and a pinned resolvable upstream revision for delivery. Verify native Linux C dependencies in the developer tooling and CI, and use target-platform conditions at the integration boundary. Keep the existing renderer-selection and headless flags.
