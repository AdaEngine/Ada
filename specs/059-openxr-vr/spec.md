# Feature Specification: OpenXR VR on Android headsets and Windows

**Feature Branch**: `codex/openxr-vr` (isolated checkout, work item `059-openxr-vr`)

**Created**: 2026-12-22

**Status**: Revised for human approval of optional hand tracking (US4, FR-010–013, SC-007–009)

**Input**: Run the same AdaEngine 3D game directly on an Android headset and as a separate PC application through OpenXR.

A player can start the game on an Android headset without a PC. Alternatively, the Windows build runs the game on the PC and presents it to the headset through SteamVR. Both modes share the scene, gameplay and input semantics. The headset vendor or PC runtime supplies the connection.

## Clarifications

### Session 2026-12-22

- Q: Which hardware and runtime should be tested first? → A: Use Meta Quest 3 for standalone and Windows through SteamVR. PICO 4 is also available for compatibility checks.
- Q: When should XREAL AURA be considered? → A: Evaluate it as the next step after the initial VR release.
- Q: Should the game also work with tracked hands when enabled? → A: Add the missing hand input, gestures and automatic controller switching, then supply an APK for headset testing.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Play directly on an Android headset (Priority: P1)

The player launches the installed game from the headset library, looks around a room and leans past an object to see what is behind it.

**Why this priority** — The standalone game must work with the PC disconnected.

**Independent Test** — Install the signed ARM64 development APK, disconnect the development cable and PC streaming, and launch from the headset.

**Acceptance Scenarios**

1. **Given** a fresh install, **when** the player starts the app, **then** the room fills the headset in stereo and stays anchored when they turn, crouch or lean.
2. **Given** a running game, **when** the player opens the system menu and returns, **then** the same scene resumes with current tracking and no stale input or sudden simulation jump.

### User Story 2 - Play the same game from Windows (Priority: P1)

The player connects the headset to SteamVR and starts the Windows executable locally.

**Why this priority** — PC rendering is an independent delivery path for the same game.

**Independent Test** — With SteamVR selected as the active OpenXR runtime and the native game APK absent, launch the packaged Windows build on an x64 PC.

**Acceptance Scenarios**

1. **Given** a headset connected to SteamVR, **when** the executable starts, **then** the same room and interactions appear with the same scale, stereo orientation and movement directions.
2. **Given** a missing runtime or disconnected headset, **when** VR startup fails, **then** the game identifies the missing prerequisite and exits cleanly. After reconnecting, the next launch works without changing project settings.

### User Story 3 - Interact with objects (Priority: P1)

The player picks up a cube with either controller, moves it and throws it toward a target.

**Why this priority** — This exercise checks depth, hand identity and gameplay timing in both builds.

**Independent Test** — Run the same small room in either mode and repeat the exercise once per hand.

**Acceptance Scenarios**

1. **Given** a controller within reach of a cube, **when** the player squeezes, moves and releases, **then** the cube follows the grip and leaves with the motion of the releasing hand. A successful grab gives a short pulse where available.
2. **Given** a held cube, **when** tracking or focus is lost, **then** the grip is cancelled without a throw. Restoring tracking with the button held requires release and a fresh press before another grab.

### User Story 4 - Play with bare hands (Priority: P1)

With hand tracking enabled on Quest 3, the player sets the controllers aside and sees their tracked fingers. They can pick up a nearby cube with a thumb–index pinch or by closing the hand around it, move it and release it toward the target. Picking up the controllers restores controller play without restarting.

**Why this priority** — The requested APK must allow a player to check optical hand interaction directly on the headset.

**Independent Test** — Launch the Quest APK with hands only, try both grabs and the reset target, then repeat with controllers and switch back.

**Acceptance Scenarios**

1. **Given** valid hand joints, **when** the player points, pinches, closes a fist or opens a palm, **then** the corresponding fingers and gesture feedback follow the correct side.
2. **Given** an object held with one hand, **when** the hand is hidden, the source changes or the system menu opens, **then** release without a throw. Require a neutral input and a new grab. A second valid side remains usable.
3. **Given** unavailable, disabled or denied hand tracking, **when** controllers are present, **then** the controller game and its reset action still work.

### Edge Cases

- A temporarily invalid view or request to skip rendering produces no partial stereo pair. Tracking recovery uses fresh poses.
- A disconnected controller becomes inactive independently. Loss of one hand must leave the other usable.
- A reference-space change invalidates old motion samples. Rebase at the runtime's change time when possible, otherwise reset to the new origin and cancel pending throws.
- A recreated Android activity replaces old activity references. A terminal session or device loss closes the session and reports how to relaunch. Temporary focus loss alone keeps the game world alive.
- Running a regular desktop or phone app without any XR software preserves its current startup, display and input behavior.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001** Games explicitly opt into VR before graphics startup. Regular builds must require no XR installation, packaging metadata or runtime probes. A requested VR launch cannot silently open a flat window.
- **FR-002** Provide independently launchable Android and Windows builds from one game source. Support Quest and PICO 4 packaging profiles with the same gameplay actions. Windows x64 uses the system-selected OpenXR runtime, with SteamVR as the required test case. Never change the system selection.
- **FR-003** Present a left and right view with their own runtime poses, fields of view and image sizes for the same predicted display time. Both eyes see the same game state. Preserve depth, orientation, occlusion and eye-specific visibility at the view edges.
- **FR-004** Expose tracked head and controller poses relative to one movable game origin, in meters. Support rotation and translation on all three axes. Prefer a floor-based play space. Expose a local-space fallback and place the example's targets within reach in either space.
- **FR-005** Expose distinct left and right grip and aim poses, tracking validity, trigger, squeeze, thumbstick axes and click, primary and secondary face buttons, and bounded per-hand vibration when available. Indicate inactive controls explicitly. Reserve system buttons for the platform.
- **FR-006** The runtime sets frame timing. Advance gameplay once per active simulation update for both eyes. Pause gameplay and stop haptics on focus loss, continue servicing the runtime, and resume without accumulating paused time.
- **FR-007** Safe cancellation covers tracking loss, pause, recreation, exit and partial startup. Never use stale poses or reuse a previous session's images. Report the failing stage and actionable recovery for missing loaders, unsupported graphics, missing devices or lost sessions.
- **FR-008** Deliver the shared room with reachable cubes, a fixed target, left/right controller indicators and a reset action. In the example, use squeeze to grab, release to throw and a primary button to reset. Expose remaining controls through visible test indicators.
- **FR-009** Keep pose and input samples transient. Diagnostics may report versions, capabilities, state transitions, timing and error codes. Exclude individual motion histories, account identifiers and device serials. The engine adds no streaming service or account requirement.
- **FR-010** Expose optional, per-side hand samples in Swift with all 26 standard OpenXR joint slots, validity, pose and radius when available, a palm pose and normal, pinch strength and pinch, pointing, open-palm and fist states. Preserve existing controller APIs. Missing joints must never become origin poses or stale samples.
- **FR-011** Select an input source per side automatically. Prefer a tracked, active physical controller while in use. Accept an active tracked hand when the controller is set aside. Ignore stale, emulated or duplicate input when the runtime identifies it. Do not require simultaneous tracking. Avoid rapid switching on transient uncertainty. Only one source can manipulate an object per side at a time.
- **FR-012** Drive direct grabs from thumb–index proximity or finger curl, with separate engage and release thresholds. Anchor the object at the pinch or palm without snapping between the two while held. Release deliberately using valid recent motion. Cancel on loss of required joints, focus, tracking space, device or source. Clear motion history and require a fresh edge. Send haptics only to an active controller.
- **FR-013** In the same room, render lightweight hand and finger markers only for valid joints and display pointing feedback. Provide a visible reset target reachable by pointing and pinching with a free hand. Keep primary-button reset. Supply signed ARM64 development APKs for Quest 3/3S and PICO 4, with Quest first. Preserve existing package IDs and development signing keys where available.

### Key Entities

- **VR session** — One runtime, headset and active game origin per process. A session owns its tracking spaces, actions and eye images until shutdown.
- **Stereo frame** — A predicted display time, two ordered views and one shared world snapshot. A skipped frame carries no scene images.
- **Controller state** — A stable side, active actions, valid poses and time-aligned motion. A cancelled interaction cannot produce a throw.
- **Hand sample** — A transient side-specific joint set and derived gestures for the current predicted time. The chosen source owns its grip until release or cancellation.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001** On a physical Quest 3, complete three cold launches per mode. In all six runs the player can look around, lean past an occluder, pick up and throw with each hand, reset the room and quit.
- **SC-002** In each mode complete five system-menu return cycles and one controller disconnect and reconnect. Observe zero stuck grips, unintended throws, duplicate updates or persistent blank views. Verify that restarting after a terminal disconnect works.
- **SC-003** In the reference room, after a 30-second warmup at a supported refresh rate of at least 72 Hz, deliver fresh stereo pairs for at least 99% of display intervals over 120 seconds of focused play in each mode. Record actual refresh, resolution, missed intervals and PC configuration. Exclude synthetic frames from the count.
- **SC-004** With VR unavailable, each tested failure gives a specific recovery message and a clean exit. A standard Android app and standard Windows game still open and render without the loader.
- **SC-005** A game author following the published guide can build, install or launch both versions from a clean checkout and complete the cube exercise without editing platform code.
- **SC-006** As a secondary check, repeat the room exercise once on PICO 4 standalone and once through SteamVR where available. Confirm stereo, head motion, both grips and release, and pause and resume. Record each result separately, including any untested combination.

- **SC-007** On Quest 3 standalone, start with controllers set aside. Grab, move and release once with each hand using each method. Observe correct handedness, finger motion, pointing and successful hands-only reset. Record any unavailable gesture or data.
- **SC-008** Exercise five transitions in each direction between hands and controllers, a hidden hand, a menu return and recovery while closed. Expect zero duplicate grabs, unintended throws, phantom joints and stuck selections. Repeat with hand tracking disabled and unavailable in a simulated runtime.
- **SC-009** Check APK signatures, loader contents, alignment and profile-specific manifests. Run the same Swift example on Windows and check controller fallback without hand support. Report actual hand availability separately for Quest, PICO and PC. Never infer hardware behavior from an emulator or synthetic poses.

## Assumptions

- The first release targets native 3D games. Quest 3 is the required device for SC-001 through SC-005. PICO 4 adds a compatibility check without duplicating the full performance suite. Keep Quest 3S in the Quest package metadata. Only report support for device and runtime pairs actually verified.
- The player has a working PC headset connection for PC play. Development sideloading is sufficient for standalone delivery. Store submission, PC streaming software, Steamworks, an editor preview or export UI, a desktop spectator view and live mode switching are outside this scope.
- Hand tracking is optional and follows headset settings and runtime capability. Mixed reality, gaze, body tracking, multiplayer and automatic locomotion remain outside this release. No changes to visionOS, other Apple targets, Linux, browser or headless presentation are intended.
- **Next step — XREAL AURA.** Evaluate the shared room on [Android XR with OpenXR](https://developer.android.com/develop/xr/openxr) using the [AURA glasses and computing puck](https://www.xreal.com/us/aura). On hardware, check Vulkan compatibility, supported environment blend modes and object visibility through the optical display. Test picking up a cube with hand input or the puck touchpad without requiring two tracked controllers. AURA packaging, hardware validation and any PC connectivity claims remain outside this release.

## AdaEngine Design

### Existing contract and ownership

The [SAGA renderer contract](../../Documentation/Designs/saga-renderer-cutover.md) keeps GPU resources and submission in SAGA. The pinned revision `0ec1175` creates its own Vulkan instance, ranks adapters and chooses a compute-capable queue. [SAGANativeRenderBackend](../../Sources/AdaRender/Backends/SAGA/SAGANativeRenderBackend.swift) requests the adapter during [render setup](../../Sources/AdaRender/RenderWorldPlugin.swift). Device negotiation must precede that singleton. XR startup failures must reach the host as recoverable errors before the existing fatal setup path.

| Owner | Responsibility |
| --- | --- |
| Optional AdaOpenXR integration | Isolate the Khronos loader and native handles, negotiate extensions, manage session state, actions, spaces, timing and projection layers. Expose one Swift entry point for the shared game. |
| AdaApp, AdaPlatform and CAndroid | Opt in at bootstrap, retain platform event handling and lifecycle, route frame ownership and startup diagnostics. Keep the platform event loop responsive during runtime waits. |
| AdaSpatial | Reuse [spatial input](../../Sources/AdaSpatial/SpatialInput.swift) and [grabs](../../Sources/AdaSpatial/SpatialInteraction.swift). Map controller grips to stable sides, expose action and motion data separately, and keep hand anatomy distinct from controller poses. Throw physics belongs to the example. |
| AdaRender and AdaCorePipelines | Render the existing 3D world from two runtime cameras, with independent culling, depth, uniforms and history. Keep native handles out of scenes and serialized assets. |
| SAGA Vulkan | Supply scoped device creation, graphics queue coordination and a GPU path to runtime-owned color images. Keep the SAGA API independent of OpenXR. |
| Tools/Android and Windows packaging | Stage a versioned Khronos loader, dependencies and notices only for VR distributions. Verify provenance, checksums, licenses and applicable advisories. |

### Presentation and lifecycle

- Use the OpenXR core headset and primary stereo contracts with opaque projection layers. Require [Vulkan enable2](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrGraphicsBindingVulkan2KHR.html). Negotiate a compatible Vulkan version, create the instance and device via the runtime, select its physical device and bind the actual shared graphics/compute queue. Reject incompatible configurations with a diagnostic. Check a multi-adapter case where the runtime chooses a different GPU from SAGA's default. D3D12 and DLSS are outside the XR path.
- This proposal includes a scoped change in the SAGA repository and a compatible AdaEngine dependency pin. Verify local integration against the corresponding checkout and clean resolution against a published revision before release. Keep the default non-XR device path unchanged. Creating a second renderer would duplicate GPU resources and bypass existing submission ordering.
- Follow the [OpenXR frame and session rules](https://registry.khronos.org/OpenXR/specs/1.1-khr/html/xrspec.html). Begin when ready, render while visible as requested, accept gameplay input only when focused, end on stopping and handle loss and exit explicitly. Serialize session operations with queue access as required. Keep Windows messages and Android lifecycle events flowing independently of desktop pacing, Choreographer and ordinary surface availability.
- For each running frame, wait, begin, synchronize active actions and locate the views at the predicted display time. Use STAGE when available and LOCAL otherwise. Convert OpenXR's negative-Z forward basis to Ada's positive-Z forward once, including rotations and motion. Retain the original runtime poses and asymmetric fields of view for submission. Use the same time and space for both eyes. End each begun frame once while valid, submitting zero layers if rendering is skipped or the pair is invalid.
- Start with sequential per-eye passes, following the [immersive host precedent](../../Sources/AdaEngineEmbeddable/VisionOS/AdaImmersiveRenderer.swift). Share a single simulation and audio listener. Keep scratch storage isolated or fenced. Use reusable offscreen targets and a GPU-only final pass into supported runtime color attachments. Respect the negotiated format, color encoding, Vulkan clip orientation and image extents. Keep depth local. Multiview can be evaluated separately.
- Acquire and wait before writing each image. Submit all writes to the bound queue and restore the required color attachment layout before [release](https://registry.khronos.org/OpenXR/specs/1.1/man/html/xrReleaseSwapchainImage.html). Enqueuing CPU work alone is insufficient. On partial failure unwind valid acquisitions in legal order, suppress incomplete layers and retire outstanding GPU work before teardown. The runtime owns the images.

### Platform delivery

- **Android** — Extend [Android packaging](../../Tools/Android/android.py) with opt-in arm64-v8a VR profiles. Share the Khronos loader, runtime discovery entries and NativeActivity resource flow. [Initialize the Android loader](https://developers.meta.com/vr/documentation/native/android/mobile-openxr/) with valid VM and application context before discovery, supply the live activity for instance creation and invalidate activity-bound resources on replacement.
- **Quest** — Use the [Meta immersive manifest](https://developers.meta.com/vr/documentation/native/android/mobile-native-manifest/?device=QUEST) with VR category, head tracking, landscape fullscreen activity and supported devices `quest3|quest3s`.
- **PICO 4** — Use [PICO OS 5.9.0 or later with the Khronos loader](https://developer.picoxr.com/document/native/). Keep Meta-specific launcher categories and device declarations out of this package. Verify immersive launch and negotiate the same required graphics capabilities before starting the game.
- **Windows** — Package the x64 loader with the application and use its normal runtime discovery. The SteamVR test starts the executable directly with a connected headset. No OpenVR API, Steam store listing or custom network transport is required.
- Use one OpenXR action set with left/right subaction paths. Suggest Touch bindings and PICO 4 bindings where supported, enabling `XR_BD_controller_interaction` only when advertised. Use the actual runtime profile on either host, including SteamVR remapping. Handle profile changes and use valid grip velocity or bounded recent samples for throws. Never derive velocity across a tracking gap.

### Optional hand tracking

Use the Khronos [XR_EXT_hand_tracking](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_hand_tracking.html) extension where advertised and supported by the system. COpenXR owns tracker creation, locating each side at the stereo frame's predicted time in its reference space, validity checks and teardown before session destruction. An unavailable tracker must leave the other side and controller path usable. Respect permission decisions. No camera access, image capture or motion logging is needed.

AdaOpenXR converts joints once into the existing game origin, exposes side-specific samples and source selection, and fills AdaSpatial's existing hand and grip resources. Use SpatialPinchState for pinch hysteresis. Keep invalid fingers out of gesture classification, retain independent sides and avoid per-frame GPU mesh creation. A common joint-based recognizer keeps basic interaction portable without a mandatory vendor gesture extension. The room uses a simple joint visualization and explicit reset target so a player can distinguish tracking loss from a failed grab.

Android packaging declares optional hand tracking for the Quest profile and keeps vendor metadata isolated. PICO and Windows use the same capability checks. A headset setting by itself cannot guarantee that a PC streaming runtime exposes hand joints. Do not change runtime selection or headset settings. XREAL AURA remains a follow-up.

### Evidence and user documentation

- Add deterministic tests for both hands, partial joints, coordinate conversion, gesture thresholds, ownership, cancellation, velocity and controller fallback. Verify hand-specific APK metadata separately from ordinary phone builds. Record physical verification separately from package and mock results.
- Extend the existing OpenXRVR DocC article and AndroidApps link with hand setup, Swift samples, controls, permission guidance, tracking limitations and a headset test sequence. Verify navigation from AdaEngine.md, the offline catalog, the shared room and both Android profiles.

- Inspect both Android manifests and loader contents independently. Verify that controller profile changes preserve gameplay action names and hand identity. Record headset model, OS, runtime and active controller profile for each hardware run.

- Cover stereo math, reference changes, skipped frames, simulated runtime errors, loss during acquisition, focus, haptics, input edges, release ordering, adapter selection and one world update per pair with deterministic tests. Verify both packaged artifacts and ordinary builds. Exercise the existing serialized GPU validation and measure the release example with runtime frame statistics. Retain per-eye evidence and a hardware run record for SC-001 through SC-004. An emulator or mock can cover error paths only.
- Publish `Sources/AdaEngine/AdaEngine.docc/Articles/Guides/OpenXRVR.md` for game authors under **3D rendering** in `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`. Cross-link from `Articles/Guides/AndroidApps.md`. Include the shared runnable room, prerequisites, build and launch commands, controller bindings, expected results, error recovery, performance costs and tested combinations.
- Verify guide navigation, build DocC, run `python scripts/check-docc-guides.py` and reproduce SC-005 with the documented commands. Check the offline guide if its inputs change. Record missing hardware or platform evidence as blocked.
