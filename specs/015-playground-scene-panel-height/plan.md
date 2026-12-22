# Implementation Plan

Use one horizontal separator in the browser scene objects panel. Keep its saved height in the open workspace. The pointer gesture starts from the actual rendered height and captures the active pointer. Keyboard steps act on that same height. A layout observer measures available space and keeps the announced range synchronized as neighboring panels or the viewport change.

The panel CSS owns layout and distributes height to the scrolling hierarchy. Reserve room for the Inspector when it is visible. Use the existing colors, text roles and panel style. Add the resize control label in both localization catalogs.

## Verification

Record Red, Green and Refactor on the production grip's pointer, keyboard, and layout-bound behavior. In Edge, verify the approved handle over the actual scene with short and long hierarchies. Exercise mouse and emulated touch, keyboard focus, compact and expanded sizes, Inspector coexistence and collapse retention. Run the contribution checker and obtain independent review.

## User documentation

Update the scene controls section of [Ada Studio Web](../../Editor/Documentation/StudioWeb.md), reachable from [Editor Guide](../../Editor/Documentation/EditorGuide.md). The example resizes the panel by dragging and using arrow keys, then scrolls the object list. Exercise it in the browser and verify the regenerated offline guides.
