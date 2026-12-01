# Feature Specification — Viewport Icons and Tool Shortcuts

**Created** 2026-12-01
**Status** Draft for approval

## User Scenarios & Testing

### Identify scene objects at a glance

A scene author sees a sun for directional light, a bulb for point light, a spotlight symbol for spot light, a video camera for a camera, and a speaker for an audio source. An explicitly authored transform marker uses a move symbol. A custom marker uses a geometric symbol.

1. Open a scene containing those entities. Their markers appear at the existing projected positions in the native 2D and 3D editing viewport when visible in the relevant mode.
2. Select a camera. Its marker remains readable and its existing frame or frustum remains available. Transform handles remain usable where supported.
3. Disable an explicit gizmo, or change its size or color in the Inspector. The editing viewport reflects the saved settings. The scene still opens without conversion.

### Switch scene tools from the keyboard

A scene author can switch tools while working in the viewport. The toolbar tooltip shows the key beside the localized tool name.

| Key | Tool |
| --- | --- |
| 1 | Select |
| 2 | Move |
| 3 | Scale |
| 4 | Rotate |

1. Focus a native edit viewport and press each of the four digit keys. The matching toolbar button becomes selected and the viewport behaves as it does when that button is clicked.
2. Hover each tool button with a pointer. Its tooltip includes the assigned key in English and Russian. On touch, the buttons remain operable and keep their visible names.
3. Type digits into the Inspector or a code editor, or press them during Play. They go to the focused control or the playing game.
4. Hold a key, press it with a command modifier, or press it during a transform drag, camera interaction, terrain stroke, or decal placement. The active edit and tool remain stable.

### See transform controls over scene geometry

A scene author can follow the Move and Scale axes and Rotate rings where they cross the grid, a camera guide, or a mesh. Hover and drag still highlight the active handle.

1. Select an entity next to a camera guide and switch between Move, Scale, and Rotate. At baseline scale, the colored strokes read at 4 points in both projections.
2. Drag a handle by its axis or ring. The wider drawing follows the same transform and hit area, including at a narrow viewport size or a different display scale.

## Requirements

- **FR-001.** Use Studio's bundled Material Symbols and existing theme roles for the editor-only marker overlay. Keep world placement, viewport clipping and existing projection behavior. Keep the authored size multiplier and color overrides. Use a 48-point default icon box, clamped to 24–72 points for custom sizes. Draw the filled icon directly over the viewport with a dark edge that follows the silhouette. Use the existing selection handles and guides to indicate selection.
- **FR-002.** Resolve directional, spot and point symbols from the runtime light components in 2D and 3D. A 2D point light with a positive spot angle uses the spot symbol. For mixed light components, prefer directional, then spot, then point. An explicit light marker without a matching light component uses the bulb. Other explicit kinds control the symbol and disabled explicit gizmos suppress their marker.
- **FR-003.** Keep authored gizmo schemas, visibility rules, camera guides, transform handles, entity picking, and normal entity cross markers compatible with existing scenes. Draw the symbols above generic cross markers and camera guide lines so they remain recognizable when overlays coincide.
- **FR-004.** In the focused native scene editing viewport, first presses on the top-row digit keys without Ctrl, Cmd, Alt or Shift invoke the same tool action as the button. The keys follow toolbar order. Preserve existing camera movement keys, edit cancellation, and platform shortcuts. Asset previews and Play keep their existing input.
- **FR-005.** Derive displayed keys and dispatched actions from the same binding definition. Show the key in pointer tooltips in both native desktop layouts, preserve localized labels and accessible names, and expose the same help on keyboard focus where the toolbar supports focus. Existing touch controls keep their labeled path. Existing browser tools and their Q/W/E/R bindings continue to work.
- **FR-006.** Increase the colored Move and Scale axes and Rotate rings from 2.5 to 4 logical points at the default viewport scale. Increase their dark outline from 5 to 6.5 points and apply the existing viewport scale factor to both widths. Preserve the existing handle geometry, hit areas, axis colors, and hover and drag highlights. Keep camera guide lines visually subordinate to the interactive handles.

## Success Criteria

- The seven marker presentations are recognizable by shape even when their colors coincide. Point, spot and directional examples render with different silhouettes. Markers stay readable against light and dark scene regions.
- Each of the four keys selects its matching tool in one press in both editing projections. Tooltips show all four bindings in both supported UI languages. The active tool stays visibly selected after pointer exit.
- Production-path checks cover explicit disabled and custom markers, existing camera guide and transform interaction, both viewport projections, typing digits into focused controls, and a scene in Play. Capture rendered desktop evidence at normal and narrow sizes. Check shared marker rendering and touch controls on iOS, including hardware keys when available.
- Move axes, Scale axes, and Rotate rings at the proposed width are distinguishable from the camera guide on a bright and dark background in normal and narrow native viewports. An off-axis click outside the current hit area still selects the scene as before.

## Assumptions

- The request refers to the native scene viewport. The browser workspace already supplies tool shortcuts and matching tooltips for its own tool set.
- The four transform toolbar actions are the requested keyboard tools. The top-row digits leave the native fly camera's W/A/S/D/Q/E inputs available.
- The requested stroke change covers the interactive transform handles in the native 2D and 3D scene viewports.

## AdaEngine Design

The native marker overlay currently uses tinted circles for all component kinds. The existing overlay keeps ownership of marker discovery, visual classification and position. Use bold silhouettes based on Studio's bundled Material Symbols. The reference provided by the contributor shows a large sun and movie camera floating directly over a perspective grid. Apply that treatment to the smaller light, sound and custom markers as well. Use pale tints for cameras and lights with enough separation from the scene behind them. The edit viewport owns tool key handling so the shortcut follows viewport focus and can reuse the toolbar's selection and redraw behavior. The shared tooltip remains in the existing toolbar control family. The native scene viewport uses the existing transform-gizmo geometry with a thicker drawing style. Separate previews and immersive overlays continue to use their current rendering styles.

The [rendered proposal](viewport-proposal.png) shows the free-standing icons on the desktop viewport and a hovered Move button. A crop shows the same toolbar with the Russian Rotate tooltip. The [stroke comparison](viewport-strokes-proposal.png) shows the default Move axes against a camera guide before and after the increase. The English and Russian samples use the existing Studio fonts. The compact toolbar placement follows the existing Studio design for editor tool strips, which draws on the compact layouts of Godot and IntelliJ IDEA.

Update the existing [AdaEditor Guide](../../Editor/Documentation/EditorGuide.md) under **Explore and edit** for scene authors. Its navigation is the existing [offline Studio documentation catalog](../../Editor/Sources/AdaEditor/Assets/Documentation/catalog.json), regenerated from the guide source. The example uses a scene with a camera, a directional light, a point light and an audio source. Click the viewport, press 2 and confirm that Move appears with its thicker handles when an entity is selected, then hover the Move button to see the key. Exercise that example in Studio and check the offline catalog with `python Editor/scripts/update-offline-documentation.py --check`.
