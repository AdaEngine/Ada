# Release browser frame and WebGPU callbacks

The WebGPU transport now binds both Promise outcomes to one Swift one-shot
callback. It uses a separate one-shot callback for early submission and
releases it when the operation settles, including submissions that skip
admission. Success still returns the byte reply and rejection still reports
the backend error.

The browser frame loop now schedules each frame using a one-shot callback.
Stopping the loop cancels the pending browser request and releases the
callback, so restarting cannot inherit the old request.

Play in the Studio browser preview uses the existing bounded queue to
publish completed frames in order. With callback reuse alone, a control
replay with the usual frame coalescing still delivered 39–51 FPS in the
first 30 seconds. The queued version delivered 59.92–60.08 FPS across 173
seconds of movement and the longest interval stayed below 50 ms.

The regression replay exercises the actual WebAssembly Player against a
copy of the local 3D project. Record live JavaScriptKit reference counts,
completed scene-frame timestamps and host submission counts through the
previous slow windows. Check the fulfilled and rejected transport paths.
