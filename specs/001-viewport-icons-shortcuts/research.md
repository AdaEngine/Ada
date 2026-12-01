# Research — Viewport Icons and Tool Shortcuts

The viewport already draws its annotated frame with camera and entity overlays. Keep classification in the world query and use cached symbol textures for the filled artwork and contour. Existing camera movement relies on W/A/S/D/Q/E, so the four digit keys follow the buttons' visual order instead. The viewport event queue limits delivery to a focused edit view. A single shared toolbar action keeps the UI and viewport models synchronized.

The transform drawing path is also used in model previews and immersive overlays. Pass the approved widths only at the scene call site and retain the current default for other callers.
