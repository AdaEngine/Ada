# Viewport controls and camera inspector in Playground

**Playground Web · Improvement 072 · Revision 1 · Proposed**

Rendered proposal: desktop (`../../.build-tools/072-preview/desktop.png`) and narrow (`../../.build-tools/072-preview/narrow.png`). The interactive preview (`../../.build-tools/072-preview/index.html`) uses the existing Studio visual tokens and an image of the reported scene.

## Context

Playground draws the selected transform and its bounds in the browser overlay. Its Player bridge does not expose authored camera projection data to that overlay. Desktop Studio already draws a camera body and projected viewport or frustum. The Playground inspector renders recognized scalar, color, and vector fields with controls. Nested `Environment3D.skybox` and `Environment3D.shadows` values fall through to its JSON editor. A build-time FPS diagnostic samples rendered Player frames during Play. The 3D engine already implements raster wireframe through its camera debug view.

## User scenarios and acceptance

1. In a 3D scene, locate cameras by their body, direction, and framing. An orthographic camera has a rectangular frame. Select a camera from the scene or hierarchy, then move or rotate it. The drawing follows its live, hierarchy-aware transform and remains aligned during camera navigation. The selected camera retains the existing transform handles and Undo. An inactive camera has a muted drawing, and a disabled or hidden object follows the editor's existing visibility rules. In a 2D scene show the authored orthographic coverage.
2. Select the camera in the starter project, open **Skybox** or **Shadows**, and change a color or shadow resolution with the normal inspector controls. The 3D scene reflects the change, and Undo restores the previous value. Reopen an older scene with partial shadow settings. Controls display runtime defaults without rewriting the scene on load. An edit preserves untouched keys, including data outside the inspector's known fields. The inspector respects scene ownership and locking.
3. Use **View** beside the viewport controls. Switch between **Solid** and **Wireframe** in a 3D scene, independently toggle **Gizmos**, **Grid**, **FPS**, and **Statistics**, then reload. The editor restores these local preferences. Wireframe displays mesh edges from the renderer. Hiding gizmos hides editor markers and handles, and prevents hidden handles from receiving drags. Scene selection still works. Play starts with the authored camera and render settings.
4. Open **View** with a keyboard or touch. Its controls remain reachable in a narrow viewport and with long English or Russian labels. Escape closes the menu and restores focus. Unsupported modes are disabled or omitted as appropriate. FPS is sampled from presented Player frames. Statistics shows the current viewport size and scene object count, plus the measured frame interval when available. It starts without made-up CPU, GPU or memory counters.

## Ownership and behavior

- Use the existing transient editor camera, Player bridge, and browser overlay. Match the desktop camera visual vocabulary, using the active projection and authored transform. Supply the camera identity and projection separately from selectable mesh bounds. Keep picking deterministic when projected camera markers overlap. Existing viewport annotations and agent/comparison overlays retain their respective toggles and ownership.
- Apply Solid and Wireframe through the 3D engine's existing raster debug view on the transient editor camera. Do not write scene files to change viewport display. Restore the editor's underlying authored render settings when leaving Wireframe. Negotiate the capability with the fixed Player. A 2D scene or an older Player without support may still use the applicable overlays.
- Use typed Skybox inputs for enabled state, zenith, horizon and ground colors, intensity, and the existing texture asset selector where compatible. Use typed Shadows inputs for enabled state, cascade count, map resolution, cascade split and blend. Put detailed shadow filter controls behind **Advanced** when the current native codec accepts them. Respect native defaults and bounds and retain unknown nested keys. Reuse component validation, revision checks, and transactions for inspector edits.
- Keep viewport preferences local to this browser and editor. Apply gizmo and grid settings without reloading the scene. The grid switch controls the editor overlay. A floor with a grid texture retains that authored texture. FPS sampling is opt-in. Statistics updates at a low rate and distinguishes unavailable measurements.
- The target is Playground Web. Keep Desktop Studio's UI and the portable scene format compatible. Use the existing English and Russian Studio theme, controls, localization, and keyboard/touch conventions. The visual proposal shows sample values for review.

## User documentation and verification

Update the **Studio Web** article in `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWeb.md`, already discoverable from the Studio topic in `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`. Update the browser guide and offline catalog where applicable. Demonstrate the feature in the existing Playground 3D starter and an orthographic scene. Verify new and older Player capability responses, capture English/Russian desktop and narrow browser states, and check the real Edit, Play, Undo and reload paths. For renderer changes, use the repository's applicable graphics validation and report unavailable platform evidence.
