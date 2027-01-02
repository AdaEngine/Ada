# Implementation Plan: Canvas Card Interactions

Use the approved [specification](spec.md) and rendered states. Keep board persistence in the existing Canvas document, use shared graph coordinates for both input and rendering, and keep presentation concerns in desktop AdaUI. Use the existing model asset preview loader and viewport, and reuse Studio image service and Codex procedural authoring. Changes to shared graph types default to the present behavior for other editors.

Persist optional Text size and per-card tint. Keep legacy Note and generation identifiers and references readable, and retain read-only and dirty-close behavior. Attach prompt controls below the selected media card. Expose compatible settings and disable sending where the configured route is unavailable.

Update `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioProjectCanvas.md` and regenerate its offline catalog. Keep the existing Studio topic and offline guide navigation. Use a legacy board, a connected text and image, and preview, resize and tint examples.

Record Red through the mounted Canvas add menu. Verify the unified menu and selection, world-coordinate socket alignment and resize, v1/v3 read and save, model job continuity, image request and cancellation, and readiness without a route. Run SwiftLint, offline documentation and the targeted Windows suites. Stage Windows Studio to inspect the approved states. Record macOS evidence where available and independent review of the final change.
