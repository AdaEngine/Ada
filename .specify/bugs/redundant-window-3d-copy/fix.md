# Avoid a redundant window transfer

Use the renderer's existing frame-local drawable path when a built-in 3D view satisfies the native window copy checks. The final 3D composite or antialiasing pass already supports writing the output itself. The presentation node can then skip its duplicate draw without changing the order of the scene and overlays. Keep the existing behavior for other graphs and for any camera that needs an intermediate target.

Run attachment retirement before selecting the native output. Check the retained depth or scene color when the preceding drawable was cleared from the cache. Leaving temporal mode retires its intermediate textures once, even when the temporal input aliases the old main texture.

Route the six final color writers through the target's completion policy. This permits deferred completion for window drawables and preserves the existing handlers for texture outputs. When global illumination debug output owns the final write, the lens and depth of field passes leave completion to it.
