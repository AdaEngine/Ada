# World-space AdaUI in scenes, Studio and AdaScript

**057-scene-spatial-ui** · Improvement to [053](../053-immersive-adaui/spec.md) · 2026-12-22

A designer should be able to place a working card beside a hero in Studio, press Play with a mouse and see the same card on visionOS. A programmer should be able to declare that layout in Swift or AdaScript. The game owns rules and commands. The scene owns placement.

## User Scenarios & Testing

### US1 — Place a UI component in a scene

Choose World Space on an entity's UI Component. Pick an existing .ui document, a native AdaScript View or a registered Swift View. Set width, height, points per metre, billboard, depth testing and interaction. Translate, rotate, scale or reparent the entity with the existing gizmo. Save, reopen and undo edits. The preview should show the same perspective, placement and occlusion as the game camera at the same pose. Edit mode selects the entity without invoking its buttons. Play allows pointer input.

### US2 — Declare an interactive panel in AdaScript

Use the current native View syntax. An ordinary content view may be placed by a scene component or by a spatial declaration. The following is the proposed authoring surface. The spatial builder and placement modifiers are new.

```ada
struct HeroCard: View {
    let title: String
    var body: some View {
        VStack {
            Text(title)
            Button("Choose") { choose() }
        }
    }
}

struct HeroPanels: View {
    var body: some View {
        SpatialView {
            Attachment(id: "hero-card") {
                HeroCard(title: "Knight")
            }
            .frame(width: 0.18, height: 0.26)
            .position(x: 0, y: 0.4, z: 1)
            .billboard(.camera)
        }
    }
}
```

Select the script and view identifier as the UI source. Link input names to @export fields and button actions to @uiAction methods on that entity in Studio. In a Swift host use the same context to exchange values with the game. A release performs one action. Cancelling performs none. A stand-alone HeroCard uses the inspector frame. Each explicit Attachment uses its declared local placement relative to the owning entity. A spatial group has no additional surrounding plane.

### US3 — Play Medival from the authored layout

Open the spatial scene in Studio to edit the card rail and status placement. Run the visionOS client using that scene, the existing card artwork and game rules. Exercise hero grabs, cancellation, card selection, orders, pause, rewards, near/far, restart and exit. Moving the board moves the panels. The existing desktop scenes retain their layout.

## Requirements

- FR-01. Extend the serializable UIComponent with a worldSpace mode. Preserve overlay and default decoding and behavior. Use the existing Transform hierarchy, centred pivot, +Y up, +Z forward and front toward −Z. Metres outside the panel, points inside. Start with 0.2 × 0.1 m, 1,000 points/m, no billboard, depth testing and interaction enabled. Reject nonfinite or nonpositive dimensions and density. Keep allocations bounded.
- FR-02. Share the retained AdaUI surface and placement logic between Swift Attachment, source-backed UIComponent and AdaScript. Scope stable IDs by owner. Retain view state across motion, reorder and billboard changes. Rebuild content on source changes. Cancel captures and release resources on removal, hiding, reload and shutdown. Invalid or duplicate declarations report diagnostics without breaking unrelated UI.
- FR-03. Support the SwiftUI-style spatial group, attachment, frame, position, depth offset, rotation and billboard in native AdaScript using the existing parser and view runtime. Keep ordinary layout modifiers and button actions inside the panel. Keep scene entities and hierarchy under ECS ownership. Host scene registration and opening an OS space remain platform responsibilities.
- FR-04. Render world-space panels with a scene camera in the shared 3D rendering path, including offscreen Studio views. Preserve alpha, clipping, perspective and opaque depth. A camera billboard faces the current viewer without modifying saved transforms. Use a shared stereo pose. A panel with depth testing disabled remains visible in front of geometry. Match input to the visible surface. Do not mount world-space UI in the flat overlay. Keep the #301 immersive host and low-level renderer compatible.
- FR-05. Route mouse, touch and immersive input through common local-hit conversion and capture. Give the front eligible control priority, block click-through and suppress duplicate game pickup. Disabling interaction makes a panel display-only. Loss of focus or tracking, removal and invalid transforms cancel input. Keep existing targeted hero drags.
- FR-06. Native Studio uses the current Inspector, localized English and Russian labels, existing theme, numeric fields, dropdowns and toggles. Only World Space reveals physical settings. Preserve editing, selection, undo, scene serialization and field/action bindings. Invalid edits keep the previous valid value and show an actionable diagnostic. The scene preview uses real content or reports why the source is unavailable. Do not execute gameplay actions in Edit.
- FR-07. Medival ships a Studio-editable spatial .ascn and native AdaScript view content. Use scene placements at runtime, actual card documents or their shared button content, and the same game state and actions. Eliminate parallel hardcoded placement in Swift. The visionOS host continues to use AdaEngine, Metal and Compositor Services without RealityKit or a second gameplay VM.

## Design and boundaries

AdaUI owns presentation settings, retention, layout and local event delivery. AdaEngine coordinates the scene and shared rendering services. The ordinary camera path and visionOS compositor consume equivalent panel data. AdaScript compiler and runtime own spatial declarations and diagnostics. Studio owns serialized scene authoring, editor-camera preview and picking. Reuse UIComponentSource, script bindings and the existing entity inspector. A dedicated editor-only approximation would make the preview diverge from Play. Storing runtime closures in the scene would prevent portable serialization.

The proposal uses Studio’s compact inspector and Godot-style entity placement. Source and bindings remain where authors already edit them. A localized field group under Render Mode contains the physical settings. Controls follow the existing keyboard, focus, contrast and 44-point mobile hit-area rules. The accompanying local mockup uses Medival artwork and is excluded from the public repository.

Target shared native AdaEngine and Ada Studio, with macOS Studio, ordinary camera rendering and the visionOS client as primary evidence. Preserve portability of scene data and avoid Apple imports in shared code. No new browser editor, volumetric child layout, extruded glyphs or custom OS lifecycle. Do not persist tracking, native view instances or GPU resources. Resolve resources through the existing project sandbox.

## Success Criteria

- SC-01. Round-trip a spatial scene and a legacy overlay scene. Verify zoom, perspective, parent rotation, active hierarchy, billboard, occlusion, interaction flags, invalid input and undo. Compare rendered Edit and Play views at matching camera transforms.
- SC-02. Compile and render the example, drive a bound value and one action, reject malformed declarations with source diagnostics and show that two owners can use the same attachment ID independently.
- SC-03. Exercise one mouse click, one touch and one synthetic pinch on transformed surfaces, a covered control, release outside and cancellation. Each completed press fires once. Each cancellation fires zero times. Edit produces zero game commands.
- SC-04. After warm-up, 120 idle frames do not rasterize unchanged card content. One binding change redraws its panel once. Teardown leaves no live captures or duplicate panels.
- SC-05. Load the Medival spatial scene, exercise all twelve cards, run a hero interaction and confirm launch on visionOS. Report simulator, real hardware and desktop evidence separately.

## User documentation

Update StudioUIScenes.md and its Studio navigation, NativeGameUI.md and VisionOSImmersive.md with an executable example, inspector settings, coordinate conventions, event routing and limitations. Refresh the offline guide. Update Medival's VisionOS README with scene editing, dependency and launch instructions. Exercise the examples and documentation checks. Publish a separate engine PR based on #301 and update the existing Medival PR #3 with its dependency.
