# Bug Assessment — UI overlays missing from scene Play and captured frames

- **Result**: in-contract

## Report and reproduction

A Studio agent added `AdaUI.UIComponent` (behaviour `overlay`, `.ui` source `@res://UI/Hud.ui`) to a scene entity. The
HUD did not appear in scene Play, in `editor.play.capture` or `editor.play.run_scenario` frames, or in `ui.get_tree`.
The agent rebuilt the HUD from 3D meshes.

`UIComponent.Behaviour.overlay` is documented as "Always render on top of scene", and `UIScenes.md` tells authors to
attach a UI Component and press Play. Not showing it is a defect within that contract.

## Root cause

- A `SceneView` game is offscreen: it has no native window and never installs `UIPlugin`, so nothing mounts or draws
  `UIComponent` overlays inside that world.
- Studio compensated only in the project Run window, where `EditorSceneUIOverlaySession` mounted the views in the
  Studio window above the game view. Scene Play had no such path.
- Frame captures read the game's offscreen texture, so even the Run window overlays were absent from captures.

## Remediation and checks

Render overlays into the game's own frame. A new AdaUI plugin, `ViewportUIOverlayPlugin`, hosts them on a surface the
size of the camera's texture target, routes the world's input to them and composes them after the cameras. Scene Play,
the Run window, isolated scenario runs and Movie Maker use it, and the window-level overlay session is removed (a view
can have only one parent).

Regression tests in `Tests/AdaEngineTests/SceneViewUIOverlayTests.swift` cover input and scene-picking, render items,
entity lifetime, a broken source, and (GPU-gated) the captured pixels with 2D and 3D cameras.

## Out of scope

- `ui.get_tree` (AdaMCP) enumerates Studio windows only; game overlays are not listed. Documented; captured frames are
  the supported way to see them.
- World-space (`default` behaviour) UI components and the AdaScript `@view` entry in captures are unchanged.
