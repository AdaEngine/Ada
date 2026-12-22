# Renderer contracts

The automatic camera method chooses the available native scaler for the active backend and uses the portable method when unavailable. Explicit portable and DLSS requests preserve their current behavior. A scaler rejection leaves valid presentation output and reports the method or fallback that produced it.

On supported Metal devices, the existing automatic or explicit hardware path-tracing setting may select fragment ray queries. Unsupported device or scene conditions retain the engine's software BVH fallback.
