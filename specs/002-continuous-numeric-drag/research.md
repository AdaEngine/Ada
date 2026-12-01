# Research — Numeric Field Pointer Capture

The platform mouse mode is acknowledged synchronously on Windows and macOS. The field should use the existing window-level owner and pass loss notification back to the field. Checking the native mode on update catches asynchronous loss without requiring further input. Holding the button still does not generate adjustment.

Ordinary X11 motion stops at the confined pointer edge. Use native relative events when supported and leave the visible absolute gesture available if the relative stream or grab is unavailable.

The shared control already distinguishes mouse, text editing, and touch. Browser pointer lock is asynchronous and the browser inspector keeps its current input path. No new public cross-platform input contract is required.

XInput2 reports raw relative motion even while the pointer is confined. Use the accelerated relative valuators for the same pointer feel as ordinary movement, skip absolute valuators, and retain core X11 button events for press and release. A single restore warp runs when capture ends. A failed native grab or an unavailable extension keeps the cursor visible.
