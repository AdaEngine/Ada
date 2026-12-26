# WebXR Room with Spatial AdaUI

Bring [OpenXRRoom](../../Sources/OpenXRRoom/OpenXRRoom.swift) to a headset browser. A player follows one link, enters VR, throws the three cubes and uses the same [Spatial AdaUI](../074-openxr-spatial-adaui/spec.md) panel without installing an app.

## User Scenarios & Testing

### User story 1 — Enter the room (P1)

Open the exported page over HTTPS in a compatible headset. Select **Enter VR**. Look around and lean sideways. Both eyes see the lit room, table, three coloured cubes, target and legible **Reset cubes** panel at consistent world positions. Exit via the browser and enter again without reloading.

### User story 2 — Play and reset (P1)

Grab a cube with either controller's squeeze, move it and release towards the target. Aim at the panel and press and release the trigger. Free cubes return to their starting positions. Repeat with a tracked hand and a fingertip pinch when available. Moving off the button before release cancels the command.

### User story 3 — Recover safely (P1)

Open the same link on a desktop with browser graphics support and no headset. Inspect the room in a flat preview. Deny a headset request, interrupt tracking during a press, or leave VR during a grab. The page explains unavailable features and remains usable. A fresh session accepts fresh input.

### Edge cases

- Unsupported graphics or an insecure origin gives a clear reason and remedy. Keep the preview whenever graphics are available. Never prompt for immersive access on page load.
- Repeated entry attempts, permission refusal, unavailable floor tracking, missing hands, replaced controllers, visibility loss, reference-space resets and stale frames must leave no duplicate loops or unintended actions.
- A lost graphics device stops presentation and offers recovery or reload. A missing eye must never display a duplicated or mismatched view.

## Requirements

### Functional requirements

- FR-01. Ship an independently exportable WebXRRoom example. Use an explicit user gesture and check immersive VR and compatible graphics support separately. Show pending, unavailable, retry and exit states as applicable. The browser's own exit control is sufficient.
- FR-02. Preserve native room scale, materials, lighting, target, cube behaviour and panel placement. Use floor-relative tracking when available and the existing local-height fallback otherwise. Keep the scene stable as the player moves.
- FR-03. Advance simulation and spatial UI once per stereo pair. Respect both eye poses, projections, target regions, depth and clipping. The panel is an interactive world-space attachment in both views. Head motion alone must not recreate it.
- FR-04. Support left and right aim and selection, squeeze-based grabbing and throwing, and optional tracked-hand input when the required joints are available. Use a single input source per side. Give UI capture priority on that side and preserve independent interaction on the other. A valid release inside resets free cubes once and clears their velocities. A held cube stays held.
- FR-05. Cancel on tracking or focus loss, input replacement, space reset, hidden target or session end. Clear grabs without throwing and require release before another press. Tear down session resources and return to one flat preview loop on exit. Keep tracking data transient and local.
- FR-06. Preserve native OpenXRRoom, ordinary web exports and existing web player controls. Limit XR startup and packaging changes to opted-in exports.

### Key entities

One room owns the cubes and panel. One active presentation mode owns frame scheduling. A tracked frame groups the viewer, eyes and available inputs. An interaction belongs to its originating source until release or cancellation.

## Success Criteria

- SC-01. Serve the exported bundle and verify real room pixels in a desktop browser. Exercise missing capabilities, denied entry and retry. A compatible headset completes two enter/play/exit cycles with one active loop and no leaked controls.
- SC-02. Verify one simulation and UI tick per pair, distinct left and right images, stable placement, text visibility and occlusion. Reject stale or incomplete pairs. Record actual headset checks separately from simulated frames.
- SC-03. Verify one reset for a valid click or pinch, zero for release outside, obstruction or interruption, and no simultaneous grab by that pointer. Verify controller throws, recovery after input loss and operation without hands.
- SC-04. Build the native sample and exercise an ordinary browser export as regressions. Record exact browser, device and supported inputs for hardware evidence. Report unavailable checks as blocked.

## Assumptions

First hardware target is Meta Quest 3 Browser with compatible WebXR and WebGPU. Assess PICO separately by capability. Desktop preview requires WebGPU. This first delivery excludes a WebGL renderer, AR, Studio export controls, Playground integration, public hosting and guaranteed haptics.

## AdaEngine Design

- Share the room and panel declarations across native and browser hosts. Keep native loaders and platform input types out of the web build. Reuse SpatialSession and existing picking, capture and gameplay semantics. A separate HTML reset overlay would lose world depth and spatial interaction.
- Use the existing web export plugin for a standalone Swift/WASM sample. The browser host owns permission, reference spaces, frame timing, tracking snapshots and teardown. SAGA owns the compatible graphics device and eye presentation. Follow the [WebXR WebGPU binding](https://immersive-web.github.io/webxr-webgpu-binding/). Use the same device for rendering and presentation, honour each view's viewport and texture layer, and restrict browser-owned frame access to its valid lifetime. Bound outstanding work and discard obsolete results on resize or exit.
- Deliver Sources/AdaEngine/AdaEngine.docc/Articles/Guides/WebXRRoom.md with export, secure serving, controls, feature checks and troubleshooting. Link it from Sources/AdaEngine/AdaEngine.docc/AdaEngine.md and OpenXRVR.md. Verify the documented export and served resources, DocC links, guide navigation and applicable offline catalog checks.
