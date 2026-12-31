# Ada Mirror for Apple TV and Apple Vision Pro

**Work item** 084-ada-mirror-apple-tv-vision-pro · **Created** 2026-12-31 · **Status** Draft for approval

Developers can pair a standalone Ada Mirror app with desktop Ada Studio and play a portable AdaScript project on Apple TV or Apple Vision Pro. Apple TV supports gameplay with the Siri Remote. Apple Vision Pro runs compatible 3D scenes in a native, head-tracked Immersive Space.

## User Scenarios & Testing

### 1. Play with a Siri Remote on Apple TV (P1)

**Independent test.** On an Apple TV with only the Siri Remote connected, pair with Studio and run an AdaScript scene that moves a marker in four directions, changes its color on the primary action and logs both.

1. Open Mirror. Read the six digits from sofa distance and enter them in Studio. Move focus to Refresh code and activate it with the remote when a fresh code is needed.
2. Run the scene. The clickpad directions move the marker. The center click triggers the primary action once per press. Releasing a direction stops movement. Play/Pause triggers the secondary action on supported Siri Remote profiles.
3. Press Back/Menu to pause and open the Mirror menu. The remote navigates Resume, Stop game and Disconnect. Resuming continues the current game. Stopping returns to paired idle. Disconnecting returns to a fresh code.
4. Pair an extended gamepad and verify its ordinary gameplay controls, including Start. Unplug or turn off a controller while it holds a direction. The held input clears.

### 2. Enter a native Immersive Space on Apple Vision Pro (P1)

**Independent test.** Run a portable 3D AdaScript scene with objects at different depths and a spatially actionable AdaUI surface. Enter immersion, verify parallax and depth by moving the head, and pinch the action to change the scene and emit a log.

1. Pair in the companion window and press Run in Studio. The game begins in the window. Choose Enter Immersive Space on the headset to open the full space. The native renderer draws the startup scene with separate eye views and uses headset tracking for viewpoint motion.
2. With the space open, change the project in Studio and press Run again. The active space renders the replacement scene and Studio receives its logs. Each deployment starts a fresh game world.
3. Use Exit Immersive Space in the Mirror window, or dismiss the space with the system. The app returns to windowed play from a fresh instance of the current snapshot and stays paired. Studio Stop ends play and returns to paired idle.
4. Run a 2D project or an AdaScript UI-only entry. It stays playable in the window, where the normal windowed interactions are available.

### 3. Use the same Studio pairing flow (P1)

**Independent test.** From desktop Studio, connect once by discovery and once by direct address to each new companion. Deploy, replace, stop, rerun and disconnect over each transport route.

1. Select the named Apple TV or Apple Vision Pro from the existing Ada Mirror picker. Confirm that duplicate names remain distinguishable by endpoint.
2. Enter the current six digits on the computer. Incorrect and expired codes start zero games. After a successful pair, a new Run uses the same connection.
3. Use a valid AdaScript project with assets. The device runs the project locally and delivers logs to Studio. A project with native-only code receives an actionable compatibility error.

### Edge Cases

- A remote button used to enter or close a menu cannot trigger the game's action for that same press. Pause, focus loss, controller disconnection, replacement and Stop clear held buttons and axes. Returning to gameplay requires a fresh press.
- If visionOS cancels or declines an immersion request, Mirror keeps windowed play available and displays a localized explanation when the system reports an error. Repeated entry requests and late completion callbacks cannot start a second world or reopen a retired space.
- When the app leaves the foreground, the last companion window closes, or the network connection ends, stop the game and retire its snapshot. Companion foreground changes caused solely by an in-app immersion transition preserve the connection. Require a fresh code after a real session end.
- If Stop or Disconnect arrives during space entry or replacement, the retired snapshot cannot start later. A failed replacement tears down its partial runtime and returns a recoverable error. The same editor can deploy a valid snapshot afterward while paired.
- If Apple Vision Pro lacks Local Network permission, show a recovery path. If discovery fails while the receiver is listening, direct connection remains available. A listener failure shows Retry without an unusable code.

## Requirements

### Functional Requirements

- **FR-001** Provide independently installable Ada Mirror development apps for tvOS 18+ and visionOS 26+ with the companion name, a foreground receiver and localized English and Russian UI. Each launches directly to the existing pairing experience.
- **FR-002** Reuse the Studio Ada Mirror destination, six-digit pairing, local discovery and direct address fallback. Preserve one editor per session, pairing deadlines, project limits, install validation, bounded logs and interoperability with existing companions.
- **FR-003** Run the deployed portable AdaScript project locally with its startup scene, assets and project input bindings. Validate compatibility for the actual receiver platform and expose a recoverable error for unsupported projects. Keep Studio Stop distinct from Disconnect.
- **FR-004** Route tvOS gameplay controls into AdaEngine's existing gamepad and input-action APIs. Clickpad directions map to D-pad buttons, center click to A, and the exposed Play/Pause input to X. Support digital clickpad directions with touch disabled and the equivalent micro-gamepad controls when the remote exposes that profile. Extended gamepads retain their own controls. Back/Menu on the Siri Remote opens the Mirror pause menu, and tvOS retains its reserved system controls.
- **FR-005** Use tvOS focus navigation for pairing, recovery and the pause menu. Pause suspends game simulation and gameplay input. Resume restores the same instance and releases menu focus. Stop from the TV reports stopped to Studio. Disconnect ends the pair.
- **FR-006** On visionOS, enter full immersion only after the user acts on the headset. Offer the action for portable scenes with a 3D startup scene playable through the immersive renderer. Use stereo scene rendering, tracked head pose and supported system pinch interactions. Adapt the initial tracked viewpoint to the authored entry camera or the runtime's scene-origin fallback. Keep 2D and UI-only entries in windowed play.
- **FR-007** Keep one active game world per deployment across windowed and immersive playback. Opening the space starts the current snapshot in a fresh immersive world. Local or system exit returns the current snapshot to a fresh windowed world. A compatible redeploy while immersed replaces the active world in the open space. A window-only redeploy returns to the window. Stop dismisses game immersion and leaves pairing intact. Disconnect retires both the space and the pair.
- **FR-008** Provide readable pairing and recovery states, visible focus on tvOS, an accessible visionOS exit control and platform-appropriate safe areas. Preserve the differences between loading, paired idle, playing, pairing failure and deployment failure. Mirror presents a local immersion transition without changing the existing peer protocol.

### Key Entities

- **Paired connection** grants a desktop Studio instance permission to run, replace and stop a project on one receiver.
- **Deployment** owns the installed portable snapshot, the active game world and its logs.
- **Presentation** identifies the active window or Immersive Space and determines the destination of local input. Presentation can change while the pairing remains active.

## Success Criteria

### Measurable Outcomes

- **SC-001** Install and launch the standalone app on a tvOS simulator and a physical Apple TV. On hardware, demonstrate pairing, visible focus, four directions, A, supported X, Back/Menu pause and resume, stopping and disconnecting. Exercise the current clickpad profile with touch disabled and one extended gamepad. Verify released inputs and a single action per press.
- **SC-002** Install and launch the standalone app on a visionOS simulator and a physical Apple Vision Pro. On hardware, verify stereo depth, head-motion parallax, a successful system pinch, canceled entry, local and system exit, replacement while immersed, Studio Stop and reconnection. Run a 2D or UI-only project in the window and confirm the immersive action is unavailable.
- **SC-003** Across the new devices, exercise Bonjour and direct address on a real LAN using macOS and Windows Studio, reject incorrect or expired codes, return recognizable game logs, and verify background and network-loss cleanup. Check interoperability with an existing companion and the existing desktop picker and saved destination.
- **SC-004** Verify rendered pairing, recovery and play-control states on both target platforms in English and Russian. On tvOS, all essential controls remain reachable from the default focus with the remote. On visionOS, the exit action remains available during immersive play and following an attempted entry error.

## Assumptions

- The companions are developer-signed apps for a trusted local network. The existing connection carries projects and logs without encryption. Store submission and internet relay are outside this work item.
- The first release offers full immersion for supported 3D scenes and windowed play for other portable entries. Tracked mode switches restart the game world from the current snapshot. A compatible redeploy inside an already open space uses the user's current presentation choice.
- Siri Remote gameplay targets documented directional and micro-gamepad inputs. Games bind those inputs through the existing project input actions. Games designed around touch-only controls may need author changes for Apple TV.

## AdaEngine Design

### Scope and ownership

This extends the [Ada Mirror contract](../083-ada-mirror/spec.md). Keep the existing portable snapshot model and device-side execution. The current Apple companion scheme targets iPhone and iPad. The visionOS Studio entry is an authoring app with its own Play window and immersive editor. The engine already provides an immersive host and a Game Controller input path.

- **App targets.** `Editor/project.yml` and the Editor package own the two new companion schemes, platform entry points, app resources and capabilities. Use a companion-only entry on both platforms, with a windowed session plus a SwiftUI immersive scene on visionOS. Preserve the existing AdaPlayer-iOS scheme and the Ada Studio VR entry. Configure the visionOS usage descriptions and Bonjour service registration. Apple documents Local Network privacy on visionOS and its absence on tvOS. [Apple Local Network privacy](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)
- **Transport and runtime.** Reuse `Editor/PlayerConnect`, the existing status and log messages, and the validation and installation boundary in `Editor/Sources/AdaEditor/Player`. Validate the snapshot against the receiver platform without requiring a new Studio export destination or rewriting existing snapshots. Use the same prepared artifact, entry scene, project input bindings and assets for windowed and immersive play. Deployments retire their runtime work before releasing session files.
- **tvOS input.** `AdaInput` owns physical controller mappings. The tvOS companion host owns focus and capture, using the platform's Game Controller event-routing boundary. Read the directional profile's cardinal pad and center click on modern remotes, and the equivalent `GCMicroGamepad` elements when that is the exposed profile. Keep extended gamepad mappings and prevent duplicate events when focus takes over. [Apple Siri Remote controller guide](https://developer.apple.com/documentation/gamecontroller/letting-players-use-their-second-generation-siri-remote-as-a-game-controller) · [Apple controller event routing](https://developer.apple.com/documentation/GameController/GCEventViewController)
- **visionOS runtime.** Use `AdaEngineEmbeddable` and its `AdaImmersiveRenderer` with Compositor Services. Adapt the portable runtime configuration and entry scene to that renderer. Keep lifecycle and presentation ownership in Mirror, with one active renderer and one simulation world, and keep the companion window available for Exit Immersive Space. Use the existing spatial interaction path and system fallback for indirect pinch. [Apple immersive Metal guide](https://developer.apple.com/documentation/CompositorServices/drawing-fully-immersive-content-using-metal) · [AdaEngine immersive rendering](../../Sources/AdaEngine/AdaEngine.docc/VisionOSImmersive.md)

### Visual proposal v1

[Rendered Apple TV and Apple Vision Pro mockups](preview.png) · SHA-256 `269bdf0fd8e5e2da2420a1d27ee3fc3321401129aa1d0dd6f7ef39261c478e51`

Adapt the current Ada Mirror pairing layout and Studio text styles. Apple TV keeps the code prominent at TV viewing distance and uses a clearly visible tvOS focus state in pairing and the pause overlay. Vision Pro uses one native window for pairing and windowed play. The lower-left mockup shows windowed play. The lower-right mockup shows the game occupying the space with the app's exit window still available. Rendered gameplay in the proposal is illustrative.

### User documentation and evidence

Update `Sources/AdaEngine/AdaEngine.docc/Articles/Guides/PlayerPreview.md` and rename its heading to cover all supported companion devices. Keep the existing DocC Topics entry in `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md` and add a cross-link in `Sources/AdaEngine/AdaEngine.docc/VisionOSImmersive.md`. Continue to surface the guide through `Documentation/DocCTheme/guides.json` and the generated offline catalog. Document installation, setup and recovery, Apple TV input bindings and the visionOS mode switching and scene prerequisites. Verify an AdaScript input-action example on TV and an authored 3D scene with a pinch action and logs on Vision Pro. Run the DocC build, `python scripts/check-docc-guides.py`, offline documentation regeneration and its `--check`, and Studio localization validation. Record simulator, physical device, transport and rendered UI evidence separately.
