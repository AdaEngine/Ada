# Fix for the redundant native-resolution window copy

- **Slug**: native-window-camera-copy
- **Assessment**: [assessment.md](assessment.md)

The built-in 2D graph can use the current BGRA8 window drawable as both scene and output attachment. This applies when the view fills the drawable, resolves at native size, and clears its own color. `UpscaleNode` already skips copies between identical attachments. The cache drops the drawable before extraction of the next frame and retires a previously cached intermediate through the existing frame retirement path.

The primary 2D draw and deferred lighting composite use the renderer's existing completion scheduling when they write straight to the drawable. Existing offscreen output callbacks keep their original scheduling. Camera-local UI and the window overlay stay at their existing graph positions.

The assessment scope expanded to the 2D and lighting completion paths and an opt-in SAGA Metal window comparison after reviewing submission and overlay behavior.
