# Research — SAGA Metal rendering parity

Use SAGA's existing `MetalNativePassContext` for the scaler passes. It keeps command ordering and declares texture access. The old MetalFX code supplies the texture formats and temporal motion conventions verified by the earlier renderer.

Reuse the fragment-based traversal. Pinned SAGA passes real Metal compute-ray-query tests and rejects render-stage acceleration bindings during MSL generation. Apple separately exposes `supportsRaytracingFromRender`. The render binding implementation must retain resources referenced by the top-level structure across native submission.
