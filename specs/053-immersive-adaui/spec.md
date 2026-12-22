# Immersive spaces and spatial AdaUI in AdaEngine

**053-immersive-adaui** · Feature · Draft · 2026-12-22

Game authors want to put interactive AdaUI views next to entities in a shared 3D world using SwiftUI-style declarations. Medival is the first consumer. The game, its controls and hand interactions must run without RealityKit.

## User Scenarios & Testing

### User Story 1 — Enter a playable space (P1)

Open Medival from the launcher. A miniature valley appears within reach and stays in place as the player looks around. The player can bring the board closer and return to the launcher. This tests the space independently of hand access.

- After opening, the board, figures, status and cards share a single stable coordinate system. Moving the board moves its children together.
- Dismiss while loading or playing, then reopen. There is one live session. A failed opening leaves a usable retry or exit.

### User Story 2 — Use a card as a spatial control (P1)

Choose a card by pinching near it or using a supported selection ray. Cards occupy separate positions along the front of the board. A selected card moves forward. A single tilted button with a press counter is an independent test.

- A press shows feedback. Releasing inside invokes the visible control once. Releasing outside or losing tracking invokes nothing.
- Moving, rotating or reordering a card retains its state. Changing its artwork updates both eyes. Empty space between cards remains usable.

### User Story 3 — Carry a hero (P1)

Pinch the traveller, lift it, bring it to the altar and release to start a run. This tests the real game rules independently of the card actions.

- The hero follows the hand from its initial grab offset. Crossing a card during a drag does not press it. Dropping applies the game's placement rules once.
- Interrupting the drag restores the previous legal position. A fresh grab succeeds. A second hand cannot take over a held hero.

### Edge Cases

Blocked hand access keeps indirect input available when supplied by the system. Unavailable world tracking on a device shows a recoverable error. A hidden panel, invalid transform, missing asset, interrupted frame or repeated close must never leave a stuck press or a live grab. A missing card reports the asset and leaves exit accessible.

## Requirements

### Functional Requirements

- FR-001. Let an author declare a named space, immersion style, world content and interactive child views. Support both mixed and full presentation on visionOS 26+. Keep the existing windowed and low-level immersive APIs usable.
- FR-002. Allow each view to have a stable ID, parent, physical size, position, depth and rotation. Ordinary layout, text, images, clipping, state, bindings and button actions work inside each surface. Moving the viewer preserves perspective, stereo depth and scene occlusion.
- FR-003. Route a gesture to one eligible target from press through release or cancellation. Support direct pinch and indirect selection. A front control blocks a hero behind it. A closer interactive hero remains reachable. Respect disabled and hidden controls.
- FR-004. Support game-controlled grab, movement, release and cancellation in parent coordinates. Clean up on pause, target removal, tracking loss, session interruption and dismissal.
- FR-005. Migrate Medival's visionOS target, including the board, figures, twelve authored cards, status, menus, reward choices and exit. Preserve game rules, resources, near/far placement, recruitment, pause, restart and siege. Keep the desktop game playable unchanged.
- FR-006. Keep view state and game updates consistent across eyes. Reuse unchanged view content and reclaim session resources on dismissal. Do not collect gaze or persist hand poses.

### Key Entities

A space owns one world per opening. An attachment identifies a live view within that space. A capture connects a single input source to a control or world entity until its interaction ends. The game owns each hero's legal position.

## Success Criteria

### Measurable Outcomes

- SC-001. Open, close and reopen twice. Each open produces a visible, playable board. After close there are zero live captures and no further ticks from that session. Exercise cancellation and retry.
- SC-002. All twelve cards display the authored artwork and invoke their matching actions. Test the center and edges of a transformed panel, overlaps, hidden controls and a gap. Each completed press produces one action and zero hero grabs. Each cancellation produces zero actions.
- SC-003. Demonstrate altar placement, a cancelled carry, a second-hand conflict, an order, a reward, pause and restart. Repeat with recorded synthetic inputs. Report physical hand tests separately.
- SC-004. In a static twelve-card scene after warm-up, 120 stereo frames produce zero new card rasterizations. One changed card redraws once for both eyes. Verify one simulation step per frame and visible text, correct depth and transparent surroundings in mixed mode.
- SC-005. Build and launch the migrated target without RealityKit imports, linkage by the game or use of its entities, views or gestures. Verify a standalone example, existing windowed UI, existing spatial interaction tests and guide links. Distinguish tests, simulator observations and headset evidence.

## Assumptions

The first release gives ordinary views physical surfaces in 3D. A card can overlap another card or sit behind a figure. Individual glyphs are flat within their own surface. Volumetric layout of arbitrary descendants, extruded text, new Studio tools and a replacement for the OS scene lifecycle are outside this scope. The existing game and local engine checkout are available together.

## AdaEngine Design

### Proposed public surface

Declare the space in AdaEngine. Only the visionOS application boundary imports SwiftUI for scene registration and opening or dismissing the space. The following proposed API illustrates one live card and a status control. The game supplies the board, card session and actions.

```swift
import AdaEngine

@MainActor
func valley(_ game: Game) -> some ImmersiveScene {
    ImmersiveSpace(id: "valley") {
        SpatialView { content in
            try game.install(in: content.world)
        } update: { content in
            game.syncSelection(in: content.world)
        } attachments: {
            Attachment(id: "card-1") {
                UISceneView(session: game.firstCard)
            }
            .frame(width: 0.072, height: 0.102)
            .position(x: -0.18, y: 0.06, z: -0.30)
            .offset(z: game.isSelected ? -0.025 : 0)
            .rotation3DEffect(.degrees(-20), axis: .x)
            .parent(game.table)

            Attachment(id: "pause") {
                Button("Pause") { game.togglePause() }
            }
            .frame(width: 0.12, height: 0.05)
            .position(x: 0, y: 0.22, z: 0)
            .parent(game.table)
        }
        .onSpatialDrag(target: game.heroes) { event in
            game.handleCarry(event, relativeTo: game.table)
        }
    }
    .immersionStyle(.mixed)
}
```

The visionOS entry point uses `valley(game).visionOSScene` alongside its launcher in a SwiftUI app's scene builder. The adapter in AdaEngineEmbeddable registers the system space and compositor layer, owns the renderer task, propagates errors and handles teardown. The launcher retains the system environment actions for opening and dismissing by ID. The engine declaration and AdaUI content can live in a file with no Apple UI imports. No platform type enters AdaUI or AdaSpatial.

### Lifetime and placement

AdaEngine owns the scene declaration, SpatialView, attachment reconciliation with the ECS world and targeted drag policy. A separate scene description avoids forcing the window-oriented AppScene startup path to own a compositor loop. Setup runs once after assets and plugins are ready. Resolve parent and target references after setup. Run update on observed state changes at safe world boundaries. Simulation uses the engine frame loop. Only the main actor mutates the world or live view tree.

AdaUI owns the Attachment builder, ordinary view content, layout, state and event delivery. Builders support conditionals and collections with stable IDs. Retain one root per ID, diagnose duplicates, cancel before unmount and discard stale session callbacks. A missing parent detaches the panel. Assign physical dimensions in metres to the attachment and ordinary points to its content. Use a centered pivot, Ada's +Z forward, local rotation, parent-space offset and then the parent transform. The default face looks toward −Z. Reject nonfinite or degenerate bounds. Pixel density can change independently of physical size and logical layout.

### Rendering and interaction

Reuse the retained offscreen AdaUI surface mechanism behind ViewportUIOverlaySurface. Draw a dirty panel to a bounded texture once, then project its unlit surface in each eye with the same world pose. Preserve clipping, alpha and text. Depth-test against geometry and provide coverage depth for visible pixels before mixed-mode composition. Transparent holes must preserve the scene or passthrough. Keep SAGA queue ordering, eye fences and the host-driven loop described in [Pipelined rendering](../../Documentation/Designs/pipelined-rendering.md). The existing flat overlay cannot supply this depth or all AdaUI primitives. Separate OS windows cannot follow each entity's transform.

AdaSpatial owns platform-independent phases, ray and proximity intersections and capture identity. Preserve ended versus cancelled at the host boundary, including events between frames. Transform contacts into the panel's local plane and map to top-left view points with Y inverted. Use the same placement and clipping as drawing. Ignore back faces and reject obstructed hits. Compare eligible hits by distance, giving UI a tie. Use semantic hit regions for controls, including transparent button backgrounds. Prevent a disabled control from activating an underlying grab. Coalesce duplicate direct and indirect reports of the same gesture. Route captured input before ordinary SpatialInteractionSystem picking, leaving unrelated hands available.

Targeted drags deliver began, changed, ended and cancelled, target identity and positions convertible to parent space. Keep the grab offset. The target handler owns motion instead of also applying free manipulation. The existing SpatialGrabbable default continues to work for other entities. Tracking loss cancels any in-flight action. No inferred release should commit it.

### Medival and verification

Replace RealityView, platform model entities, gesture targets and the SwiftUI in-world status panel with engine content. Use the engine asset and script paths for the existing models and RealmSystem, Hand and Cards rules. Keep board conversion in the game. Avoid a second game simulation, duplicate Gravity compilation and per-frame JSON model mirroring. Load Card1.ui through Card12.ui via AdaUI's validated document, UISceneInstance and UIBindingContext. Mount each choose button subtree with its artwork, actions and local layout, excluding the desktop dock's outer positioning. Preserve the authored desktop documents. Remove the prototype's partial document decoder. No game-specific card schema or action IDs belong in AdaEngine.

Test deterministic input, identity, transforms, cancellation, geometry occlusion and redraw counts without a headset. Build and run the Metal host on the available simulator. Where world tracking is unavailable, allow an explicitly identified simulator-only fixed viewer with synthetic input for inspection. Keep this out of device builds. Check close, retry and permission denial. Record any unverified hardware behavior, especially binocular alignment, hand reach and mixed passthrough. Compare frame cost and texture memory for one and twelve panels.

### User documentation

Update [VisionOSImmersive.md](../../Sources/AdaEngine/AdaEngine.docc/VisionOSImmersive.md) for game authors and link it alongside VisionOSWindowed in [AdaEngine.md](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md). Include prerequisites, hand permission, a buildable button and grabbable example, units, lifecycle, mixed depth, performance, troubleshooting and simulator limits. Explain the existing window host and low-level renderer choices. Build the example, verify DocC links and run the guide checks. Update Medival's launch and interaction instructions for the migrated target.
