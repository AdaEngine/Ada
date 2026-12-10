# Feature Specification: Third-person starter and live agent edits in Ada Playground

- **Created** 2026-12-05
- **Status** Draft for approval
- **Input** Make the default new 3D project in Ada Playground a simple playable scene with a 3D humanoid and third-person controls. Let the creator watch the agent build a level in the scene viewport. The supplied screenshots illustrate the starting composition and the in-scene progress marker.

## User Scenarios & Testing

### User Story 1 — Create a playable 3D project (P1)

A creator opens Create, chooses the default 3D starter, and sees a humanoid standing on a lit test ground under a sky. They choose Play and can immediately control the character from a camera behind and above it.

**Independent test.** Create a project using the 3D card and use Play. Walk forward, backward and diagonally, orbit the camera, jump and land, then stop and play again.

1. Given a fresh project, creating it opens an editable scene and shows the character, ground and sky in the first ready viewport.
2. Given a running scene with focus in the game view, WASD or the arrow keys move the character relative to the camera. The character turns toward the direction of travel, and the camera follows without losing sight of it.
3. Given a running scene, dragging inside the game view orbits the camera. Space jumps once from the ground and the character lands back on the ground.
4. Given a running scene, Stop returns to the authored scene. The next Play starts at the saved spawn with the initial camera.

### User Story 2 — Build on the starter (P2)

A creator can move the spawn, change the scene, or edit the controller before saving. The starter can travel with the project when it is reopened or exported.

**Independent test.** Move the character spawn on the test ground, save and reopen the project, and verify Play starts there. Export ZIP, import it into another Playground workspace, and repeat the controls check.

1. The hierarchy exposes the character, camera, environment and ground as editable objects. The controller and character model are project files.
2. A new 3D project started from the Playground assistant has the same starter available as its initial document. The assistant can edit it as part of fulfilling the creator's request.
3. Saved projects load their saved scene, even when that scene is empty. The 2D project and Valley of winds still open from their own cards.

### User Story 3 — Watch the agent build a level (P1)

A creator sends a request to add a ramp and an arch to a Playground level. While Ada AI works, the creator sees parts of the level appear in the editing viewport in the order they are applied. A small Ada AI marker shows where the latest visible edit landed.

**Independent test.** On an open 3D project, run a controlled agent response that adds two groups of geometry in successive valid edits, with time for the viewport to render the first edit. Watch both stages before the response completes. Repeat with a rejected edit, a hidden or removed target, and Stop during an in-flight viewport load.

1. Given an active build request, the viewport shows Ada AI's working status. When a committed scene edit renders, added and changed objects appear in the actual level even while the response continues.
2. Given a visible, on-screen edited object, the marker sits near that object and follows it as the creator moves the editor camera or resizes the viewport. The creator can select objects and use the camera with the marker visible.
3. Before an object is ready, or when the latest change has no visible on-screen object, the same status appears in the viewport's fixed status area. A rejected edit leaves the last accepted scene state and uses the existing tool diagnostics.
4. When the run finishes, is stopped, or fails, the marker clears. Completed edits stay in the project and use the normal Undo history. Play displays the game view with its own status.

### Edge Cases

- Releasing movement input or leaving the game view clears held controls. Panels and the assistant keep their own input focus.
- A jump requires a fresh press while standing on the ground. Walking off the test ground brings the character back to its saved spawn.
- The authored editor view and Play camera can move independently. Runtime input and movement affect only the current Play session.
- A newer edit, Undo, project switch or Play transition supersedes pending viewport work. Only the displayed revision of the current open 3D project can supply an anchor.
- For deletion, scene-wide changes, off-screen or hidden objects, and pending assets, the agent status uses the fixed placement. Approval and load failures remain visible through the existing controls and diagnostics.

## Requirements

### Functional Requirements

- **FR-001.** The default 3D starter for browser Playground includes a clearly visible humanoid, ground, sky, light and perspective camera. The Create card identifies the playable starter in English and Russian using the existing card layout.
- **FR-002.** Play provides camera-relative movement, facing, a following and orbiting third-person camera, and a grounded jump. Diagonal movement uses the same top speed as straight movement. Pointer dragging orbits the camera until release.
- **FR-003.** The character starts on the ground, lands on its surface, and returns to the saved spawn after falling past it.
- **FR-004.** The character, controller and their dependencies are stored with each new project. Creation, save, reopen and ZIP round-trip preserve a working scene with project-relative references. Launching the starter uses bundled assets and local gameplay.
- **FR-005.** Editing shows saved scene state and Play runs a temporary instance. The starter applies only when Playground creates a new default 3D project. Existing projects load their saved documents, and the 2D and Valley of winds cards produce their respective scenes.
- **FR-006.** The browser guide documents how to create, play and customize the scene, including the keyboard and pointer controls.
- **FR-007.** During an agent build in an open 3D Playground project, the edit viewport presents committed scene changes as they become ready. A coherent transaction appears together. The viewport may coalesce rapid edits while a newer version is being prepared.
- **FR-008.** Display one compact, localized Ada AI status in the editing viewport. Anchor it to a visible object from the latest rendered agent scene edit when space permits, with a fixed placement otherwise. Render the marker as editor chrome with pointer input passing through to the scene and with text conveying the working state.
- **FR-009.** Scope the marker to the originating project, active agent run and accepted editor frame. Clear it on completion, cancellation, failure, project switch or entry into Play. Saving, exporting and Undo operate on the authored document.
- **FR-010.** Keep the existing approval and transaction boundaries. The viewport continues to use the user's editing camera and selection as geometry appears. The agent's progress view also works in existing 3D projects.

## Success Criteria

- **SC-001.** One project selection and one Play action produce a scene with a visible, controllable character and all required assets and controls in place.
- **SC-002.** In one play session the creator can move in all four camera-relative directions, orbit to see the face and back, jump and land, and walk off the ground to return to the spawn.
- **SC-003.** Stop followed by Play resets the unmodified starter to its initial pose and camera. Save/reopen and ZIP export/import each preserve an intentional spawn edit and working controls.
- **SC-004.** Existing project, 2D and Valley fixtures retain their own scene contents and creation paths.
- **SC-005.** A browser run with two staged edits shows the first group in the viewport before the second commit and the second group before the agent finishes. The markers match the rendered objects.
- **SC-006.** In that run, orbiting and resizing keep the marker attached to its target or return it to the fixed position. Stopping the run clears it, and Undo removes the last applied edit through the existing history.
- **SC-007.** Rejected transactions, pending off-screen edits, and stale loads from another project produce zero object markers. Play and exported game views show zero agent markers.

## Assumptions

- The first playable starter targets Playground's keyboard-and-pointer browser workflow.
- The scene is a small test ground for a new project. The controller handles movement over this ground, jumping and a walk-off reset.
- Reuse the Quaternius mannequin bundled with Ada Studio under its existing CC0 notice. A relaxed standing pose, cool daylight and neutral ground give the scene an Ada look.
- Live build progress refers to the editing viewport in the browser. The creator can choose which project view to keep open during the run, including the scene and Play.

## AdaEngine Design

- **Contract and scope.** This improvement supersedes the default-scene behavior in [Browser 3D starter](../../Documentation/Designs/browser-3d-starter.md). The viewport uses its ground grid in genuinely empty scenes. The supplied screenshot shows the scene composition of a humanoid on an open test ground. The browser shell owns the project choices.
- **Ownership.** The WebUI starter factory owns the new snapshot and is shared by direct and assistant creation. Build and Play use the existing AdaWebPlayer scene path. The starter's controller is project-authored AdaScript with input actions, scene transforms and bounded ground handling. The current browser Player loads 3D models and runs project scripts in Play. A physics-based controller for arbitrary geometry would require the browser Player to support authored 3D physics. Keeping the controller and model in the authored project lets the creator inspect and replace them.
- **Scene structure.** Keep the player model under the player root, with the ground, sky and sun grouped under the environment. Keep the camera independently oriented so it can orbit while the character turns. Frame the whole character in Edit and from the rear in Play. Include a contact shadow and enough floor markings to make motion and depth easy to read.
- **Live progress ownership.** WebUI associates successful agent scene edits with the existing document transactions, project identity and run. The browser Player owns frame readiness, object bounds, and projection with the live editor camera. Use the existing snapshot/preview queue and scene revisions to show committed stages during a response, and keep the latest-frame diagnostics already supplied to the agent. Prefer these boundaries over progressive mutation of an unvalidated tool batch or an independent renderer.
- **Marker states.** Reuse the viewport status and accent treatments from Studio. In Edit, after a visible changed object is present in the accepted frame, show a small marker at its projected bounds. Keep its label within viewport chrome and clear the object anchor if it cannot be placed without overlap. While the agent is preparing an edit, waiting for approval, or working on an off-screen object, use fixed status and the existing permission surface. The label uses a static presentation at reduced motion and appears in English and Russian. On completion and in Play the viewport displays its normal status.
- **Visual proposals.** [Create card and scene views](proposal.png) show the starter's framing and palette. [Live agent edits](agent-progress.png) shows the waiting state, two applied stages, and the scene after the run. The renderings illustrate the design for review.
- **Guide and evidence.** Update the Playground entry and saving/recovery/agents sections in [Ada Studio Web](../../Editor/Documentation/StudioWeb.md) and link the guide from project creation in [AdaEditor Guide](../../Editor/Documentation/EditorGuide.md). Verify **Create → 3D Starter → Play** with movement, orbit, jump, Stop and a ZIP round-trip. Verify live build with a repeatable, two-edit ramp-and-arch response using a controllable test provider and the exported AdaPlayer. Check valid and rejected edits, revision races, cancellation, Undo, camera and viewport changes, and Play. Check the English/Russian card and marker at normal and narrow widths, guide navigation, and the offline guide snapshot.
