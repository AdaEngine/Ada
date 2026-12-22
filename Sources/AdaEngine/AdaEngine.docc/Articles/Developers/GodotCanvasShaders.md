# Import a Godot sprite shader

Use the host CLI to convert a local Godot 4 canvas fragment into a sprite material. The original source stays on the development machine. The game loads a versioned JSON asset with linked WGSL, SAGA reflection and parameter defaults.

For a full-screen effect before the 2D HUD, see <doc:CameraPostEffects>.

For a native sprite module see <doc:WESLShaders>. Desktop Studio can import either source type from Assets using the bottom Shader Editor.

## Import Sprite Outline

From the engine checkout, create an output directory or use the existing Swift build directory. The examples include the [CC0 Sprite Outline](https://godotlearning.com/shaders/sprite-outline) and an independent time-driven tint.

```sh
python ada_tool.py import-canvas Examples/CanvasShaders/sprite_outline.gdshader .build-tools/outline.canvasmaterial
python ada_tool.py import-canvas Examples/CanvasShaders/tint.gdshader .build-tools/tint.canvasmaterial
```

The host needs Python 3.9+ and the native Swift build environment. For repeated runs, build with `swift build --product AdaShaderGraphBaker` and pass `--baker` with that executable's path. Only use trusted local tools and artifacts. Copy the generated files into your packaged GameAssets directory before export. The browser uses the same baked fragments and needs no source importer. Verify exported resources and target backend pixels before shipping.

Run the included desktop game with `swift run CanvasDemo` to see the outside, inside and animated materials side by side. It reads the precompiled files in `Examples/CanvasShaders/GameAssets`. To try changes, use those paths as the import destinations and rebuild the demo.

## Draw from Swift

Use a texture with a transparent border at least as wide as the outside stroke. The sprite rectangle clips the result. Inside mode recolours existing pixels and works with tightly cropped art. An atlas slice supplies its own normalized region. Use nearest filtering for pixel art.

```swift
import AdaAssets
import AdaRender
import AdaSprite

func outlinedPair(texture: Texture2D) async throws -> (Sprite, Sprite) {
    let asset = try await AssetsManager.loadFresh(CanvasMaterialAsset.self, at: "@res://GameAssets/outline.canvasmaterial")
    let outside = try ImportedCanvasMaterial(artifact: asset.artifact)
    let inside = try ImportedCanvasMaterial(artifact: asset.artifact)
    try outside.setValue([2], for: "width")
    try outside.setValue([1, 0, 0, 1], for: "color")
    try inside.setValue([1], for: "inside")
    try inside.setValue([2], for: "pattern")
    var first = Sprite(texture: texture)
    var second = Sprite(texture: texture, flipX: true, flipY: true)
    try first.setCanvasMaterial(outside)
    try second.setCanvasMaterial(inside)
    return (first, second)
}
```

Spawn each sprite with its own transform. Retain the material to update it during play. Width accepts integers 1 through 8. Pattern selects diamond (0), circle (1) or square (2). Boolean values use 0 and 1. Supply linear RGBA components for `source_color` in the same working space as the sprite tint. Numeric defaults pass through unchanged. There is no colour picker conversion.

Use stretch mode. Clear an existing graph before attaching a canvas material. To switch back call `try sprite.setCanvasMaterial(nil)`. If you change layout or graph selection later, call `try sprite.validateMaterials()`. Inspect `compilationError` on a failed draw.

## Supported source

Declare `shader_type canvas_item;` and optionally `render_mode unshaded;`. Both use normal sprite alpha blending. Provide one `void fragment()`. An optional vertex function may forward COLOR into one vec4 varying. Fragment COLOR starts as the texture sample multiplied by tint and opacity. Assign COLOR or COLOR.rgb to change it. RGB writes keep alpha.

- UV follows sprite flips. REGION_RECT is the normalized origin and positive extent of the unflipped slice. TEXTURE is the underlying texture and TEXTURE_PIXEL_SIZE is its reciprocal size. The outline explicitly tests slice bounds before sampling.
- TIME uses elapsed render-world seconds modulo 3600. The clock ignores invalid deltas and jumps over one second.
- Use int, float, bool or vec2 through vec4, literal uniform defaults, two-argument hint_range, integer hint_enum and vec4 source_color. Use initialized locals, constants, previously declared helpers, constructors, swizzles, arithmetic, comparisons, logical expressions, braced if/else, return, break and continue.
- Supported calls include abs, all, min, max, floor, mix, sin, cos, clamp, greaterThanEqual and lessThanEqual. Explicit texture reads use level zero. Use `textureLod(TEXTURE, uv, 0.0)`.
- Each loop must follow `for (int x = -width; x <= width; x++)` with an optional extra condition joined by &&. The integer uniform must be bounded within 0 through 8. Two levels allow at most 17 Ã— 17 iterations per nest. Limits are 32 uniforms, 64 KiB of input and 128 KiB of generated fragment source before linking.

## Reimport and diagnose failures

Run the same command after editing the source. Parser diagnostics point to file, line and column. Fix the first unsupported token, then retry. Includes, arbitrary vertex edits, screen reads, lighting stages and unbounded loops are unsupported. For native shader code see <doc:WESLShaders>. The CLI only replaces the destination after both variants pass the host checks. A failed first import leaves no new material. Reload a successful replacement and recreate the instances.

To run the example on a supported desktop GPU, set `ADA_CANVAS_FIXTURES` to the absolute directory holding both generated files, set `ADAENGINE_SAGA_WINDOWLESS=1`, then run `swift test --filter importedCanvasPixels`. The test renders both sprite layouts and writes 512 Ã— 256 BGRA readbacks in that directory.
