# Feature Specification: Playground component coverage

**Feature Branch**: `020-playground-component-coverage`

**Created**: 2026-12-09

**Status**: Draft, waiting for human review. Nothing below is approved.

**Input**: The Playground's "Add component" menu offers few components, and there is no 3D physics. Native Ada Studio
authors many more components than the browser can add. The request is to widen the set the browser Playground can
author **and run**, without publishing a component the Web Player cannot run.

**Visual proposal**: none new. The menu is generated from the agent contract, so new components appear as extra
rows in the menu approved by spec 019 (`specs/019-playground-editor-workspace/mockups/editor.html`). See
[User documentation and visual check](#user-documentation-and-visual-check) for the one open layout question.

**Scope**: `StudioRuntimeCapabilities` (StudioCore), the Web Player decoder and plugin set (`Tools/AdaWebPlayer`), the
browser field list in `EditorAgentWebContract.swift`, the checked-in `agent-contract.json`, the WebUI component names
and validation, localization, tests and `Editor/Documentation/StudioWeb.md`. Native Studio authoring is unchanged.

## Findings that shape this design

These were read from the code at commit `3edc4cf6` (branch `claude/admiring-ptolemy-438854`), not assumed.

1. **Three lists must agree, and nothing but a test keeps them in step.** A component is addable only when it is in
   `StudioRuntimeCapabilities.components`. It is *runnable* only when `PlayerSceneComponents.prepare` has a `case` for
   it (otherwise the Player throws "Unsupported Web Player component"). `EditorAgentWebContract` fails the contract
   export when a capability has no native descriptor, but nothing fails when a capability has no Player `case`.
2. **The set today is 13, not 14.** `agent-contract.json` and the capability set list: Transform, Visibility,
   Camera, Sprite, TileMap, Mesh2D, Mesh3D, Model3DSource, DirectionalLight, PointLight, Environment3D,
   PhysicsBody2D, AudioSource. `ModelAnimationPlayback3D` is **not** in it, although the request counted it.
3. **The Player already runs most of the engine plugins these components need.** `PlayerScene` installs
   `Core3DPlugin`, `Model3DPlugin`, `SpritePlugin`, `Mesh2DPlugin`, `TileMapPlugin`, `AudioPlugin`, and
   `Physics2DPlugin` (play mode only). `Model3DPlugin` already registers and runs `SpotLightComponent`,
   `ModelAnimationPlayback3DComponent`, `CharacterLocomotion3DComponent`, `Terrain3D`/`Terrain3DSource` and the
   model-collision systems. `SpritePlugin` already registers `SpriteAnimator` and the 2D `ParticleEmitter`. So many
   components need **only a decode case**, not a new plugin.
4. **Missing plugins.** `Physics3DPlugin` (3D bodies, character controller, raycast, overlap), `Light2DPlugin`
   (2D lights, occluders, modulate) and `Camera2DControllerPlugin` are not installed by the Player.
5. **Box3D is already linked into the wasm Player.** `AdaPhysics` depends on `box3d` unconditionally and the Player
   links `AdaPhysics` for Box2D, so the C library compiles for wasm32 today. `PhysicsSimulationThreading` forces one
   worker under `#if WASM`. What is **not** known is whether a Box3D world steps correctly at runtime in the browser
   (SIMD paths, `setjmp`-free build, memory growth). There is no existing browser evidence, so this is a spike with a
   hard pass/fail gate, not an assumption.
6. **New render pipelines need shaders the wasm export prelinks.** The browser loads prelinked WGSL produced by the
   exporter from WESL sources. `light2d_*.wesl`, `line.wesl` (used by the 3D physics debug draw) and `particles_3d.wesl`
   exist, but only a browser run proves the export links them. Treat each as unproven until a fixture renders.
7. **Asset-backed components cannot be decoded lazily on wasm.** Native descriptors for `SpriteAnimator` and
   `ParticleEmitter` throw "scene resources must be preloaded on WebAssembly" under `#if WASM`. They need a
   preload step the Player does not have. This is a separate design problem and is deferred (slice 4).
8. **The WebUI menu is contract-driven.** `componentChoices` lists `contract.components`; `addComponentOperations`
   inserts required components. The WebUI needs *no menu code change* for a new component. It does need a display name
   (`ui/inspector.jsx`), en/ru strings, and, for payloads that need the Player to validate them,
   an entry in `nativeChecks` (`authoring-validation.js`) with a matching case in `PlayerAgentBridge.swift`.
9. **Spec 019 is not in this checkout.** `authoring-actions.js` and the Add-component menu exist only as uncommitted
   work in the main checkout. Implementation here must wait for 019 to land, or be done on top of it. Contract,
   Player and StudioCore changes do not depend on it.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Add and run 3D physics in the browser (Priority: P1)

A creator adds a floor and a cube to a 3D scene, gives the floor a static body and the cube a dynamic body, presses
Run, and watches the cube fall and rest on the floor.

**Why this priority**: it is the gap the user reported, and it is the largest piece of missing runtime.

**Independent Test**: in the Empty 3D starter, add `PhysicsBody3DComponent` (static) to a plane and (dynamic) to a
cube above it. Run. The cube comes to rest on the plane. Stop restores the authored positions.

**Acceptance Scenarios**:

1. **Given** an entity, **When** the creator opens Add component, **Then** "Physics Body 3D" is listed with box and
   sphere shapes, mode, sensor, gravity scale, velocities, material and mass, and nothing the Player ignores.
2. **Given** a scene with a dynamic body above a static body, **When** Run starts, **Then** the dynamic body falls,
   collides, and settles within the Box3D tolerance, and the scene diagnostics show no error.
3. **Given** the editor viewport (not Play), **Then** bodies do not simulate and entities keep authored transforms,
   as Physics 2D already behaves.
4. **Given** a project without 3D physics components, **Then** `Physics3DPlugin` is not installed and frame time and
   wasm startup are unchanged.

---

### User Story 2 - More lights and animation controls without new engine work (Priority: P1)

A creator adds a spot light and plays a model animation by component, both using engine systems the Player already
runs.

**Why this priority**: lowest risk and immediate value; it also closes the `ModelAnimationPlayback3D` discrepancy.

**Independent Test**: add a Spot Light 3D aimed at a mesh and a Model Animation Playback 3D to a model; Run; the cone
lights the mesh and the clip plays.

**Acceptance Scenarios**:

1. **Given** a Spot Light 3D with inner/outer cone angles, **Then** the Player renders the cone and rejects an inner
   angle greater than the outer angle, a non-positive range, or a non-finite value before spawning anything.
2. **Given** a Model Animation Playback 3D that names a clip missing from the model, **Then** the scene reports a
   clear diagnostic and still loads (animation is a runtime concern, not a scene-validity one).

---

### User Story 3 - 2D lighting and camera follow (Priority: P2)

A creator adds a 2D light, an occluder, and a camera that follows a target, then runs the 2D scene.

**Why this priority**: valuable for 2D games, but each needs a plugin and a shader link proven in a browser first.

**Independent Test**: a 2D scene with one `Light2D`, one `LightOccluder2D` and a `Camera2DController` following a
`CameraTarget2D`; the golden fixture asserts a lit region, a shadowed region and a moved camera.

**Acceptance Scenarios**:

1. **Given** the components, **When** Run starts, **Then** `Light2DPlugin` and `Camera2DControllerPlugin` are
   installed only if the scene uses them.
2. **Given** a 2D scene without lights, **Then** the 2D render graph is not patched.

---

### User Story 4 - Never advertise what cannot run (Priority: P1)

A maintainer adds a component to the capability list and cannot publish it unless the Player decodes and runs it.

**Why this priority**: this is the standing requirement of the request, and the root cause of the current gap.

**Independent Test**: remove a Player `case` for a listed component; the check fails with the component's name.

**Acceptance Scenarios**:

1. **Given** every component in `StudioRuntimeCapabilities.components`, **Then** a single browser fixture scene that
   contains each one loads in the Player with no "Unsupported Web Player component" error.
2. **Given** a capability with no browser field list, **Then** export fails instead of silently advertising every
   native field.

---

### Deferred (not in this change)

Slice 4: components that need a resource preload mechanism (`SpriteAnimator`, 2D `ParticleEmitter`,
`ParticleEmitter3D`, `Terrain3D`, `Terrain3DSource`, `CharacterLocomotion3D` with its clips). Also `SpineSource`,
`SceneInstance`, `UIComponent`, `CompanionPanel`, the navigation components and the controller/raycast/overlap
components. They remain unlisted. The reasons are in Findings 6 and 7 and in the table below.

### Edge Cases

- A scene saved by native Studio with a component the Player does not run: still fails as a unit with the existing
  "Unsupported Web Player component" message (unchanged).
- 3D physics and `Terrain`/model collision interplay: only box and sphere shapes are authorable; mesh colliders from
  `Model3DSource` stay ignored in the browser (listed in `ignoredNativeFields`) until a separate decision.
- Non-finite or negative mass, friction, restitution or density; zero or non-finite shape size; velocity with NaN.
- A dynamic body with no Transform: the descriptor requires Transform and the menu adds it.
- Entity removed during Run, scene replaced while bodies exist: the Box3D world is rebuilt with the new world,
  with no leak across Play/Stop cycles (checked by running Play/Stop repeatedly in the fixture).
- Large scenes: the Box3D body count the browser can step at 60 fps is measured, not promised (see Success Criteria).

## Requirements *(mandatory)*

### Component order and gates

| Slice | Components | New Player work | Gate before it is listed |
| --- | --- | --- | --- |
| 1 | `SpotLightComponent`, `ModelAnimationPlayback3DComponent` | decode cases and validation only | host decode tests and one browser frame |
| 2 | `PhysicsBody3DComponent` | `Physics3DPlugin` in Play, gravity from project settings | **spike**: a Box3D world steps in Chromium; golden fixture; Play/Stop soak |
| 3 | `Light2D`, `LightOccluder2D`, `LightModulate2D`, `Camera2DController`, `CameraTarget2D` | `Light2DPlugin`, `Camera2DControllerPlugin` on demand | prelinked WGSL proven by a golden fixture |
| 4 (deferred) | animator, particles, terrain, locomotion | resource preload design | its own spec |

Slice 2's spike result decides whether 3D physics ships in this change. If Box3D cannot step in the browser, the
change ships slices 1 and 3, 3D physics stays unlisted, and the finding is recorded here with evidence.

### Functional Requirements

- **FR-001**: `StudioRuntimeCapabilities.components` MUST contain a component only after the Player decodes it and
  the matching slice gate in the table has passed.
- **FR-002**: For every listed component the Player MUST validate the payload before any entity spawns, with a
  specific message, using the existing `invalid(...)` error path. Validation that does not need a renderer MUST live
  in a host-testable type (as `AdaWebPlayerMesh2D` does) so it has unit tests.
- **FR-003**: `EditorAgentWebContract.browserFields` MUST list the browser-supported fields of every new component;
  native fields the Player ignores appear in `ignoredNativeFields` and are not editable in the browser.
- **FR-004**: `Editor/WebUI/assets/agent-contract.json` MUST be regenerated by
  `Editor/scripts/export-web-agent-contract.py` and `--check` MUST pass.
- **FR-005**: The Player MUST install `Physics3DPlugin` only in Play mode and only when the scene contains a 3D
  physics component. It MUST use the project's 3D physics gravity and sub-step settings when present and the native
  defaults (`[0, -9.81, 0]`, 2) otherwise. The editor viewport MUST NOT simulate.
- **FR-006**: `Light2DPlugin` and `Camera2DControllerPlugin` MUST be installed only when the scene contains their
  components.
- **FR-007**: The WebUI MUST show a localized display name (English and Russian) for each new component and MUST
  route payloads the Player must validate through `nativeChecks` with a matching `PlayerAgentBridge` case.
- **FR-008**: A parity check MUST fail when a capability has no Player decode case. The browser fixture that loads
  one scene containing every listed component is that check for runtime; the host test compares the capability set
  with the contract (as `EditorAgentWebContractTests` does today).
- **FR-009**: `Editor/Documentation/StudioWeb.md` MUST gain a "Components in the browser Player" section that
  lists every supported component, its browser-editable fields and limits, and what is deliberately unsupported.
- **FR-010**: Existing scenes and the 13 current components MUST keep decoding unchanged.

### Key Entities

- **Capability set**: `StudioRuntimeCapabilities.components`, the single publication list.
- **Browser field list**: `browserFields`, the per-component subset of native fields the Player honours.
- **Agent contract**: `agent-contract.json`, generated from the two lists and native descriptors; feeds the menu,
  the inspector and the agent.
- **Slice gate**: the evidence a component must have before it is added to the capability set.

## Alternatives considered

- **Publish everything the native registry has**: rejected; the Player would throw on scene load. The request forbids it.
- **Decode through `RuntimeTypeRegistry` generically** (so no per-component case): rejected for now. It would run
  arbitrary Decodable engine components in the browser without field filtering, validation or a browser fixture. The
  explicit case plus a validated payload is how every current component works, and keeps failures as a unit.
- **Install every plugin always**: rejected; `Physics3DPlugin` adds a debug line pipeline and a Box3D world, and
  `Light2DPlugin` patches the 2D render graph. Both cost startup and frame time for scenes that do not use them.
- **Ship slices 1–3 as one drop**: rejected; slices have different risk. Slice 2 depends on a spike that may fail.

## Platform and compatibility impact

- Browser (WASM/WebGPU): new decode paths; conditional plugins; no change to scenes that use none of them.
- Native Studio and native Player: unchanged. Scene file format unchanged (names and payloads are native Studio's own).
- Hosted Playground: new components are available after the Player and WebUI are redeployed together; an older Player
  would reject a new component, so the contract and Player ship in one export (already how the contract is built).
- Windows builds export wasm through the Ubuntu WSL worker; the spike and fixtures run there.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: The Add component menu lists every component in the passed slices, and zero components the Player
  cannot decode (checked by the all-components fixture and the contract parity test).
- **SC-002**: A dynamic Box3D body above a static one comes to rest within 0.05 m of the analytic rest position
  within 3 seconds of Play in Chromium with WebGPU, deterministically across 10 runs (golden fixture
  `Tests/WebGolden/SAGAPhysics3D`).
- **SC-003**: Ten consecutive Play/Stop cycles leave no growth in wasm memory beyond a recorded tolerance and no
  console error.
- **SC-004**: Frame time of the Empty 3D starter with 3D physics absent is within noise of today's baseline
  (the plugin is not installed); with 100 dynamic boxes it is measured and reported, not promised.
- **SC-005**: Each invalid payload class in FR-002 fails scene preparation with a distinct message and spawns nothing
  (host tests).
- **SC-006**: `python script/check_contribution.py` for the item passes locally; browser, Mac/Metal and Android
  checks that cannot run here are reported as blocked, not passed.

## Assumptions

- Box3D, `Physics3DPlugin` and the existing descriptors behave in the browser as on desktop apart from the single
  worker. This is the assumption the spike tests.
- Slice 1 needs no new shader; Slice 3's shaders are already WESL and only need the export link proven.
- Only box and sphere 3D shapes are authorable, matching the native descriptor.
- The Player keeps rejecting unknown components; this change does not add a script-component fallback.

## Test plan (Red → Green → Refactor)

- **Red** (host, Swift Testing): contract parity test fails for a capability with no browser field list; decode
  tests for each new payload (Studio default payload must decode unchanged) and each invalid class from SC-005.
- **Green**: add capability entries, decode cases, validation types, `browserFields`, regenerated contract.
- **Browser**: `SAGAPhysics3D` (rest position), `SAGAComponents` (all listed components load; spot-light cone lit
  pixels), and, for slice 3, `SAGALight2D`. Each asserts colors and positions, not recorded images, following
  `SAGAMesh2D`. Run through `script/web_golden_saga.mjs`.
- **WebUI** (`node --test "test/*.test.mjs"`): the menu lists the new entries from the contract, adding Physics Body 3D
  adds Transform when missing, display names exist in en and ru, undo removes what the menu added.
- **Spike** (before any slice 2 code merges): a throwaway fixture steps a Box3D world in Chromium and records the
  result in this document.

## User documentation and visual check

- **Article**: new section "Components in the browser Player" in `Editor/Documentation/StudioWeb.md` (the guide that
  already holds "2D meshes in the browser Player"), plus a verified example scene per slice.
  Navigation: the guide is already part of the editor documentation; `update-offline-documentation.py --check`
  verifies the offline snapshot. Localization: en and ru UI strings in `Editor/WebUI`.
- **Visual**: the menu gains rows. The 019 mockup shows a short list. With about 17 entries the menu must scroll
  and keep keyboard navigation (the 019 menu already specifies this). Open question 3 asks whether a grouped menu
  (3D, 2D, Audio) is wanted; if yes, a new mockup is needed before implementation.
- **Rendered check at completion**: the Add component menu in Chromium desktop and a narrow window, en and ru,
  with the new rows, keyboard focus and scroll. Screenshots are part of the handoff.

## Open questions for the human

1. **Scope split.** Ship slices 1 and 2 (spot light, animation playback, 3D physics) first, then slice 3 (2D lights,
   camera follow) as its own change? The recommendation is yes: slice 3 is independent, and 2D lighting needs its own
   fixture. Slice 4 stays deferred.
2. **Physics settings.** Should the Player read gravity and sub-steps from the project's 3D physics settings
   (the recommendation, matching native Play), or use the fixed defaults until the browser settings UI exposes them?
3. **Menu layout.** Keep one flat scrolling list (the recommendation, no new visual), or group entries by category
   (3D, 2D, Audio), which needs a new mockup and approval first?

## Review record

Independent review: pending. Design approval: pending. No code has been written for this feature.
