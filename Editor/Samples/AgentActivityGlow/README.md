# Agent Activity Glow — sample

Turn off the effect in **Settings → General → Appearance → Agent activity glow**. The setting takes effect immediately in all windows, persists across launches, and leaves the agent running. The glow is on by default. The same panel offers **Accent color**, **Effect radius** (how far the glow extends into the window, 4–100 px), and **Opacity** (0–100%). The default radius is 24 px and the default opacity is 45%. The color defaults to the current theme. Select **Use theme color** to reset a custom color.

A soft wave moves around the window perimeter, with a thin bright edge, a colored glow extending inward, and a transparent center. The hues derive from one `accent` with a slight shift in either direction. A gray accent produces a neutral glow.

The sample source is in [`agent_activity.wesl`](../../Sources/AdaEditor/Assets/Shaders/agent_activity.wesl). The [Studio layer](../../Sources/AdaEditor/UI/Editor/EditorAgentActivityBackground.swift) uses the same module on SAGA. The `agentActivityGlow` function accepts the effect parameters directly and returns a color for the fragment stage.

Call the function from the fragment stage as shown below.

```wgsl
let result = agentActivityGlow(
    position, size, elapsedSeconds * speed, accentRGB,
    activity, intensity, width, radius, hueSpread
);
```

The sample starts with `accentRGB = vec3f(0.42, 0.36, 1.0)`, `activity = 1.0`, `intensity = 1.15`, `width = 42.0`, `radius = 14.0`, and `speed = 1.0`. The editor settings are described above.

Run this command from the AdaEngine root to compile the WGSL stages.

```sh
ADAENGINE_WEB_EXPORT=1 swift run AdaShaderTranspilerTool \
  --input Editor/Sources/AdaEditor/Assets/Shaders/agent_activity.wesl \
  --wesl-dependency ada_engine=Sources/AdaRender/Assets/Shaders/WESL \
  --output-directory /tmp/ada-agent-glow --web-stages
```

- `position`, `size`, `width`, and `radius` use logical pixels with the origin at the top left. Both dimensions of `size` must exceed 2 px, and `width >= 1`.
- `elapsedSeconds` is monotonic time since the effect started. The sample uses a `speed` in the range 0–2.
- `accentRGB` uses RGB values in the range 0–1 in the target render surface's color space. Convert the input color as appropriate when moving to a linear pipeline.
- `activity` ranges from 0 to 1 and controls fading in and out. Waiting and editing can use illustrative intensity values of 0.6 and 1.15, respectively.
- The result is premultiplied RGBA. Blend with `ONE, ONE_MINUS_SRC_ALPHA` and use RGB directly.
- Draw a separate window overlay with hit testing disabled and keep the content layout intact. Match the window's corner radius, using 0 for square corners.
- Under Reduce Motion, freeze time, change colors immediately, and keep the text status visible. Pause time and rendering while the window is hidden.

## States

Pass these states manually to check the effect.

| State | Color | Wave motion | `hueSpread` |
| --- | --- | --- | --- |
| `working` | Configurable accent | Normal speed | 0.065 |
| `completed` | Green `#34D27B` | Stops, then fades out after 3 seconds | 0.012 |
| `needsInput` — tool approval or another user action | Yellow `#F5C842` | 0.32 times normal speed | 0.012 |
| `failed` — error | Red `#F06464` | 0.15 times normal speed | 0.012 |

The app resolves the state and passes the corresponding RGB as `accent`. Store the user's accent separately and restore it on return to `working`. Each status has a fixed color. A narrow `hueSpread` keeps green, yellow, and red recognizable around the perimeter.

Color and speed ease toward their new values using `1 - exp(-deltaSeconds * 14)`. The glow uses a separate 300 ms fade when it appears or disappears. After entering `completed`, the green glow holds for 3 seconds and fades out over 300 ms. A new operation with a new activity ID restarts the timer. Settings changes preserve the timer. The monotonic clock accounts for time while the app is suspended. Under Reduce Motion, transitions are immediate, the waves are still, and the completion timer continues to run.

Text and an icon also show the status. For an agent connection, errors take priority over waiting for the user, and waiting takes priority over working. Enter `completed` only after successful completion is confirmed and all pending approvals or actions have cleared. Applied edits alone are insufficient to confirm completion.

Pass `hueSpread = 0.065` for `working`.

In Studio, the effect uses `UIShaderMaterial`, passes the background layer size, and updates the uniforms in place. The working accent comes from settings or `theme.editorColors.blue`. Opacity applies to the entire premultiplied RGBA value, including the edge. When disabled, the layer stays until the fade finishes. Rendering and wave phase updates stop once the layer is hidden.

In the editor, `EditorAgentActivityOverlay` draws over the interface along the entire outer window perimeter, including the toolbar, footer, and side strips. It ignores the safe area, leaves the center transparent, and passes clicks through. Panels keep their own backgrounds, and `EditorSafeAreaBackground` provides the regular background. The overlay uses the latest operation for that window. `needsAttention` means an approval or another explicitly registered user action is pending. Cancellation hides the effect, and a connection error appears in red. Status comes from recorded operation state.

`@Uniform` binds the entire `EditorAgentGlowMaterial` block to `EditorAgentGlowParameters`, whose members include `u_Color`, `u_Geometry`, and `u_Style`. The material system updates the entire reflected uniform buffer. The Metal test reads back the values uploaded through `CustomMaterial` before using them to draw.
