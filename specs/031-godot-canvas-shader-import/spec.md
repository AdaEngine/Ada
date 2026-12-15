# Feature Specification: Import Godot canvas shaders

**Feature Branch**: `codex/godot-canvas-shader-impor
**Created**: 2026-12-15
**Status**: Draf
**Input**: Explore reusing Godot shaders in AdaEngine, starting with Sprite Outline and Pixelate.

## Decision for review

Add an opt-in, build-time importer for a documented subset of Godot 4 `canvas_item` shaders. Give the imported shader a normal Ada material and compile the generated WESL/WGSL through the existing SAGA path. Ship sprite shaders first. Define an explicit camera-stage contract for screen-reading shaders as the next milestone, gated by separate render evidence. The first release is usable from a Swift game and the host CLI. Studio drag-and-drop, inspector controls and AdaScript bindings are follow-up decisions.

Godot's shader language embeds renderer semantics such as initial `COLOR`, sprite regions and prior-framebuffer reads. Parsing the source is only one part of compatibility. A generic GLSL conversion would still need these semantics and would reopen a retired input path. A hand port is a sensible one-off for an individual effect, but it does not let a developer reuse another supported shader. A Godot runtime dependency would duplicate rendering responsibilities. An explicit importer preserves Ada's existing runtime and makes unsupported features visible. [Godot shading language](https://docs.godotengine.org/en/stable/tutorials/shaders/shader_reference/shading_language.html) · [Ada WESL guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Developers/WESLShaders.md) · [Ada shader cutover design](../../Documentation/Designs/saga-renderer-cutover.md)

## User Scenarios & Testing

### User Story 1 - Reuse a Godot sprite shader (P1)

A game developer imports the original `sprite_outline.gdshader`, applies the resulting material to an Ada sprite and changes its width, colour, inside/outside mode and pattern from Swift.

1. A local import of the pinned Sprite Outline source produces a usable material through the documented CLI. The example app loads it and draws the effect without a hand edit to the source or generated output.
2. Sprite tint and opacity, horizontal and vertical flipping, and a frame with opaque neighbouring atlas content preserve the expected rendering. Outside strokes stop at the drawable rectangle. The example supplies transparent padding, and the guide explains when inside mode is useful.
3. Two sprite instances share a shader and keep independent parameter values. A second, independently authored canvas fixture, such as a time-driven tint, uses the same importer and material path.

### User Story 2 - Identify an unsupported shader (P1)

A developer gets a diagnostic at the original file, line and column when a shader needs an unsupported stage, built-in, hint, syntax feature or unbounded loop. The diagnostic names the unsupported feature and indicates the available path when one exists. Failed reimports preserve the last valid artifact and report a failure. A first import failure creates no loadable artifact.

### User Story 3 - Apply an imported full-screen effect (P2, follow-up milestone)

A developer imports the original `pixelate.gdshader` and attaches it to one Ada 2D camera. It reads completed scene colour and changes pixel block size, colour steps and dithering while the game runs. The HUD is drawn after the effect. Moving or resizing the window keeps the block grid anchored to the affected viewport, and another camera without the effect renders normally.

## Requirements

### FR-001 - Import and load

- The host tool accepts an explicitly opted-in local `.gdshader` file, retains its source identity and emits a versioned material artifact containing generated shader stages and typed parameter metadata. Output is deterministic for the same source, importer version and options. Validate the entire artifact before replacement.
- Reuse the WESL compiler, SAGA validation, reflection, asset packaging and backend loading conventions. Export generated artifacts with the project so the browser does not need the importer, Godot or a network dependency. Runtime assets bind reflected parameters and apply their defaults. Keep existing WESL and Shader Graph assets working.
- An invalid source, version or material binding reports a recoverable error. A broken material must not terminate rendering or make an unrelated sprite disappear. The guide explains reimport and error recovery.

### FR-002 - Sprite compatibility in the first release

- Support `shader_type canvas_item` with a fragment stage and the vertex-stage subset needed to pass supported built-ins through varyings. Support the source constructs used by both sprite fixtures, including typed scalar/vector expressions and constructors, swizzles and supported assignments, helper functions, conditionals, bounded loops, texture reads, constants and typed uniforms. Support required uniform metadata such as `source_color`, `hint_range` and `hint_enum`, including defaults and colour interpretation. Document the accepted grammar and built-in mapping with runnable examples.
- Supply the Godot meanings needed by the fixtures for `COLOR` at vertex/fragment entry and fragment output, `TEXTURE`, `TEXTURE_PIXEL_SIZE`, `UV`, `REGION_RECT` and `TIME`. The vertex colour carries sprite tint, and default fragment colour includes the texture sample exactly once. Preserve partial writes such as `COLOR.rgb` and pass explicit atlas bounds and texture dimensions through the real sprite draw path. Record how Ada defines the time source, including rollover, in the compatibility guide. Limit supported render modes to default alpha blending and the explicitly described unshaded behavior. Reject unsupported modes instead of silently substituting output.
- Integrate through the existing sprite custom-material seams. Imported materials and editable Shader Graph materials remain distinct choices for a sprite. An attempt to bind both returns a diagnostic. Preserve ordering, asset decoding for pre-existing scenes and batching for sprites that do not use imported materials. Explicitly diagnose incompatible sprite layout modes if their texture bounds cannot be represented in the first release.
- Establish source, static loop and generated shader limits and document them. Loops controlled by the outline width are accepted through a provable bound. Keep accepted uniform values within the range used by that proof. Reject source includes or features that would load arbitrary project files, perform unsupported resource writes or require unbounded execution.

### FR-003 - Screen-reading compatibility in the follow-up milestone

- An explicit Ada 2D camera effect receives a readable snapshot of that camera's completed scene colour and writes to a separate destination. It runs on the viewport-sized scene image after scene scaling and before HUD composition. Use graph ordering and texture ownership to make that contract true even where scene, 2D lighting and UI currently share an end-pass marker. Do not sample an aliased render-to-texture destination. The built-in Pixel Perfect path behaves as before on cameras without an effect. Diagnose an effect combined with Pixel Perfect or a texture target until that composition has its own rendering evidence. Make the cost of the additional full-screen pass measurable.
- Add one nearest, clamped screen texture binding for `hint_screen_texture`, viewport-relative `FRAGCOORD`, `SCREEN_UV`, `SCREEN_PIXEL_SIZE`, explicit level-zero sampling and the fixed-size constant array support used by the Pixelate fixture. Define the scene colour encoding and verify the dithering calculation within the stated tolerances. An unset or size-zero view performs no effect. Recreate size-dependent resources when the viewport changes.
- The initial camera milestone supports one effect per 2D camera. Arbitrary copy-on-draw, Godot layer ordering, screen mipmaps, depth reads, stacked effects, and 3D camera integration require separate contracts and evidence. Until that milestone is available, `hint_screen_texture` in a sprite import produces a specific unsupported-feature diagnostic.

### Scope boundary

This is source import for a versioned Godot 4 canvas subset. Godot project and resource formats (`.tscn`, `.tres`, UID files), shader includes, spatial/particle/sky/fog stages, custom lighting, arbitrary vertex geometry edits and multipass behavior are outside the first release. A visual Studio workflow is outside this spec's first release and needs its own proposal before UI changes.

## Success Criteria

- **SC-001**: The pinned, unmodified [Sprite Outline](https://godotlearning.com/shaders/sprite-outline) source and a second independent sprite fixture compile, load, and render through normal project paths. Record Godot reference frames and Ada readbacks or screenshots for the supported fixtures. Check outline shape, widths, tint/alpha, flips, atlas isolation and documented clipping at region edges.
- **SC-002**: Import and regression tests cover supported uniform/default metadata, conflicting material selections, malformed sources, unsupported built-ins/stages, unsafe loop bounds, original-source diagnostics and last-good replacement. A scene without imported shaders shows the same output and follows the same batching path.
- **SC-003**: Validate the generated artifacts with the headless SAGA path, and run representative projects with Windows Vulkan, Apple Metal and an exported browser WebGPU build before claiming support on those paths. Record GPU evidence, platform limitations and any missing checks. Validate existing shader and sprite behavior through `script/validate_gpu.sh` and contributor validation. Review differences against a stated tolerance before accepting references.
- **SC-004**: The follow-up milestone renders the pinned, unmodified [Pixelate](https://godotlearning.com/shaders/pixelate) source through the camera path. Verify block size 1, odd/even block sizes, partial edges, palette steps, dithering, window resize, multiple cameras and sharp HUD. Profile the extra pass. Unsupported viewport/presentation paths remain explicitly outside its published support until verified.

## User documentation

Add `Sources/AdaEngine/AdaEngine.docc/Articles/Developers/GodotCanvasShaders.md`, link it through `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md` and the existing WESL guide, and document the host command in `Documentation/Tooling.md`. The article walks a Swift game developer from import and parameter overrides to rendered Sprite Outline, explains atlas padding, lists the supported subset and describes how to read diagnostics. Add the camera example when that milestone ships. Run the exact documented import, sample app and browser export, and check DocC links and navigation.
