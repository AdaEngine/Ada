# Write shaders under the scene

In desktop Ada Studio, choose **Tools > Shader Editor** beside **Build**. Drag the top edge of the dock to adjust its height. Open a file in Assets or use **Edit shader** on an assigned material to go directly to the shader. The scene stays visible above the code. Open a `.shadergraph` asset for the node-based workspace. The inspector edits one selected component.

The toolbar shows the file name and a dot for unsaved changes. Use the cross beside the name to close the file. The target menu chooses Sprite or 2D Camera. Hover over each icon to see its action. The eye toggles automatic preview and the lightning bolt compiles once. The last button changes with the file state. Use the down arrow to import, the disk to save edits or the circular arrow to rebuild a saved shader. The bottom bar shows the language and any compiler diagnostic.

## Set up the host

Use a trusted engine SDK with the Python tools and a matching AdaShaderGraphBaker. Studio looks for Python 3.9 or newer on PATH. The SDK needs script/ada_tools and the baker in bin or a SwiftPM debug or release build. For a development setup build the AdaShaderGraphBaker product in an engine checkout, then set ADAENGINE_PACKAGE_PATH to the checkout and ADA_CANVAS_BAKER to the absolute executable path before launching Studio. Keep the tools outside the game project. No Godot installation is required.

| Source | Sprite material | 2D camera post-effect |
| --- | --- | --- |
| Godot 4 .gdshader | canvas_item fragment with sprite texture | canvas_item with hint_screen_texture |
| .wesl | sprite(uv, tint) | effect(uv) |

Godot import handles a limited canvas subset. Start with the unmodified sprite_outline.gdshader or pixelate.gdshader in Examples/CanvasShaders. WESL modules can import local helper files from their package. Stage entry points and bindings belong to the engine.

## Make a frost effect

1. Open a project, add a textured Sprite in Stretch mode and select it. In the empty Shader Editor choose WESL, Sprite, name the file Frost and click **New Shader**. Alternatively use **Import Assets** to copy frost.wesl into the project.
2. Confirm Sprite as the target and press **Import**. Choose Frost.wesl in the sprite Material field. Clear any existing Shader Graph explicitly before switching.
3. Set Amount to zero to see the original sprite. Set it back to one, then edit the ice colour in the bottom panel. With the eye enabled, edits compile after a short pause. Click the eye to turn off automatic preview and use **Compile** to control when the scene updates.
4. Assign the same material to another sprite. Editing the shared file changes both previews. The inspector keeps separate overrides. **Reset** returns the selected component to the declared defaults.
5. Save the shader and the scene. The shader file and its baked sibling belong together in version control.

```wgsl
// @param amount float 1
fn sprite(uv: vec2f, tint: vec4f) -> vec4f {
    let c = sample_sprite(uv) * tint;
    let ice = vec3f(0.20, 0.85, 1.0);
    return vec4f(mix(c.rgb, ice, 0.65 * amount()), c.a);
}
```

## Change the camera picture

Close the current shader and choose WESL and 2D Camera to create a grayscale effect. Or import pixelate.gdshader and confirm 2D Camera. Assign the result in **Post-effect** on an orthographic window camera with Pixel Perfect disabled. Set pixel size to 4, then 16. The scene changes before the HUD. A second camera can use different values or no effect.

```wgsl
// @param amount float 1
fn effect(uv: vec2f) -> vec4f {
    let c = scene(uv);
    let gray = dot(c.rgb, vec3f(0.299, 0.587, 0.114));
    return vec4f(mix(c.rgb, vec3f(gray), clamp(amount(), 0.0, 1.0)), c.a);
}
```

## Recover and export

A preview stays in the editor. **Save** writes the source and attempts an import. **Reimport** rebuilds the saved source. A syntax error leaves the previous working picture available. Use the diagnostic to locate the error, repair it and save again. When a parameter is removed or changes type, open affected scenes, save outstanding edits and review the field list. **Reset and save scenes** removes incompatible overrides and saves the affected scenes before replacing the material. Cancel keeps the old material. Reimport if a scene changed during confirmation. Keep copies of unsaved text before reopening a file changed externally.

Before Play or export, save the source and scene and verify the import status. The runtime consumes the validated .canvasmaterial or .cameraeffect dependency with the scene overrides. The player does not need the compiler. If a baked file is missing, restore the original source at its project path and reimport it. For node-based materials see [Shader Graph](doc:StudioShaderGraph).
