# Feature Specification · Studio Playtest Tools

- **Work item** `041-studio-playtest-tools`
- **Created** 2026-12-17
- **Status** Approved with toolbar refinements

## User Scenarios & Testing

### User Story 1 · See live game statistics (P1)

A game creator starts Scene Play in Studio or runs a local AdaScript project in its own window. They open **Stats** from the player toolbar to see how quickly the game is producing frames and how much work the scene is doing.

**Independent test.** Play the same 3D sample through both entry points. Open Stats, see frame and scene measurements for each run, expand a section, and dismiss the panel. Stop, change the scene, and confirm the next run supplies its own values.

1. **Given** a fresh run, **when** Stats opens, **then** the panel immediately opens, shows collecting or unavailable states as appropriate, and shows live values after sampling.
2. **Given** a visible Stats panel, **when** the creator pauses, **then** it labels the last live snapshot as paused. On resume it gathers a fresh timing interval.
3. **Given** the player has focus, **when** the creator opens a section or dismisses the overlay, **then** the player handles that action without sending the click or key to the game.
4. **Given** Studio's existing Performance panel has a target for this run, **when** the creator selects **Open Performance**, **then** Studio opens that target.

### User Story 2 · Control the running game (P1)

A game creator pauses a difficult moment, advances one update, and resumes at half speed. They temporarily mute the game and can play again with the original sound level.

**Independent test.** In a scene with a moving scripted object, an animation, physics, and a sound, compare displacement at 0.5×, 1× and 2×, exercise pause and step, and toggle mute.

1. **Given** the game is running, **when** the creator pauses, **then** the gameplay state freezes and the toolbar, Stats and Inspector remain usable.
2. **Given** the game is paused, **when** the creator clicks **Step**, **then** the game advances one simulation update and remains paused. Resume starts from the next update.
3. **Given** game audio is available, **when** the creator mutes and unmutes, **then** only the active game output goes silent and its pre-mute gain returns.

### User Story 3 · Inspect live 2D and 3D objects (P1)

A game creator switches from **Input** to **2D** or **3D**, clicks an object in the running scene, and reads its current components in the Studio Inspector. They can hide the selection indicator to view the frame cleanly.

**Independent test.** Select overlapping sprites in 2D and near and far 3D objects in 3D, including an object spawned during play in the separate Windows player. Hide and restore its indicator, click empty space, then switch to Input and play.

1. **Given** Input mode, **when** the creator interacts with the game canvas, **then** the game receives its normal keyboard, pointer, gamepad and supported capture input.
2. **Given** 2D or 3D mode, **when** the creator clicks a visible object, **then** the appropriate runtime entity is selected and its live details appear in Studio Inspector.
3. **Given** a selected object, **when** the creator turns off the eye toggle, **then** its marker disappears and Inspector keeps showing that object.
4. **Given** a selected runtime entity disappears or a new scene replaces the current one, **when** selection is refreshed, **then** the stale marker and Inspector selection clear.

### User Story 4 · Try different game window sizes (P2)

A game creator runs a local project in a separate window. They pick a size or enter their own, see the actual game area dimensions, and switch between windowed, maximized and full-screen presentations supported by the host.

**Independent test.** Choose 1280 × 720, a portrait preset and a valid custom size. Verify shown dimensions after manual resizing, switching modes and returning to the previous windowed size.

1. **Given** a supported separate window, **when** the creator changes the size preset or the native window size, **then** the toolbar shows the actual game area after layout.
2. **Given** an invalid custom size, **when** the creator tries to apply it, **then** the previous size remains and the invalid field shows a localized error.
3. **Given** an embedded play view, **when** Studio's panel resizes, **then** the same dimensions display reflects the embedded game area and the player controls stay accessible.

### Edge Cases

- Stop during startup, repeated Play, scene replacement, child-process crash, and late messages reset the affected session. A hidden or waiting panel cannot show values from an earlier run.
- During loading, focus loss or capture cancellation, the game cannot retain a held key or captured pointer that Studio has already released. A press started on a player control is consumed by that control.
- Regions outside the drawn game image, including letterbox bars, are ineligible for picking. Clicks in player menus and Stats cannot pick through them. A paused or resized frame uses its own camera and game rectangle for picking.
- A backend may lack a GPU timestamp feature or have partial geometry data. An accurate zero is valid only when enabled measurement observed zero work. Missing values have a clear unavailable state.
- Rendered sizes may differ from requested sizes because of display scale, window manager limits or full-screen mode. Show the observed game area and label any separate render-buffer size explicitly.

## Requirements

### Functional Requirements

- **FR-001.** Provide a labeled **Stats** toggle in the desktop Scene Play viewport and standalone desktop AdaScript game window. Start closed by default, except when the separate player's existing build-target diagnostics preference enables it. The toggle controls a single visible panel in that window. Provide expand and collapse controls and support Escape dismissal with focus return. The game retains input outside the panel when Input mode is active.
- **FR-002.** Provide four collapsible groups. Open **Frame** and **Scene** initially. Keep each group's expansion until the session ends.
  - **Frame:** FPS and mean interval from newly published game frames, using wall time over a rolling interval of approximately one second. Include main simulation CPU wall time and, where a coherent timestamp measurement exists for the game frame, GPU frame time.
  - **Scene:** Live entity count, render-buffer dimensions in pixels and game draw commands issued for a frame. Include triangle and vertex counts as submitted geometry when measurable. Label estimates, partial values and unavailable values distinctly. Issued draw counts require an observation at draw emission.
  - **Memory:** Resident memory for the process hosting the game, labeled as Studio process or game process. Include tracked GPU allocations only when the renderer reports attributable values and make their limited coverage clear.
  - **Animation:** Playing model and sprite animators of the supported types and instantiated skinned meshes. Report actual runtime counts and label their scope.
- **FR-003.** Show frame and scene values within two seconds of opening Stats during steady Play. Refresh the visible panel at most four times a second. Stop Stats-specific collection when it closes, preserve the last valid snapshot during pause, and clear the timing interval on resume. Exclude editor, selection guides, toolbox and Stats draws from game render counts. Avoid synchronous GPU waits, frame transfers and per-frame messages for the overlay.
- **FR-004.** Show **Open Performance** when Studio can select the exact existing profiling target for this run. Offer the action only when that association is available to the player. Preserve existing independent profiling and the exported Swift diagnostics overlay.
- **FR-005.** Provide icons for Pause/Resume and single-update Step. Step is enabled only during pause and advances one update using the normal fixed-step duration, independent of the selected speed. Gameplay scripts, animations and physics pause together. Already playing audio can be controlled separately through Mute.
- **FR-006.** Provide a speed menu with 0.25×, 0.5×, 1×, 1.5× and 2×, defaulting to 1× on new runs. Apply speed to gameplay variable time and fixed-tick accrual. Preserve the physics integration interval and existing real-time catch-up budget. Editor UI, input handling and Stats use unscaled time. Pause and resume discard accumulated wall time spent paused.
- **FR-007.** Provide a single segmented **Input / 2D / 3D** control with mutually exclusive selection, starting in Input. Entering either inspection segment releases game capture and held controls, consumes game-directed input while inspecting, and keeps game simulation running unless separately paused. Returning to Input restores normal forwarding and capture on game focus. Provide a way to release pointer capture from the keyboard so toolbar actions remain reachable.
- **FR-008.** In 2D, pick the top visible eligible sprite, mesh or other supported scene drawable using the displayed game camera and render order. In 3D, pick the nearest visible eligible surface under the ray cast from the displayed game camera, with spatial bounds as a broad phase. In both modes click empty playable space to clear the selection. Retain the existing entity list as a keyboard-accessible fallback for objects with no pickable geometry. Read-only Inspector snapshots identify runtime entities, including dynamically spawned entities and entities living in the isolated Windows player.
- **FR-009.** Show a selection outline or bounds marker in 2D and a read-only selection gizmo in 3D. A **Show selection indicator** toggle hides or restores the marker without clearing the selection. Input mode hides inspection markers while keeping the selection available to Inspector. Player controls and markers stay outside the game render and its captures. Project scene and game camera settings receive no changes from playtest controls.
- **FR-010.** Show actual game area width and height in the toolbar. On supported separate windows, use a shared dropdown for Project size, 1280 × 720, 1920 × 1080, 720 × 1280 and Custom. Custom fields are labeled and validate before applying. Provide Windowed, Maximized and Full Screen where the platform exposes distinct native behaviors. Returning to Windowed restores the last valid windowed size. Display sizes in the same units used to request the window content area. Keep any physical render-pixel value separately labeled in Stats.
- **FR-011.** Provide a Mute toggle for the active game's sound output. Restore the previous game gain when unmuting or releasing the session. Show the disabled state when audio is unavailable. The rest of Studio and unrelated sessions keep their own sound output.
- **FR-012.** Reuse Ada Studio theme roles, its existing typography and Material Symbols. Use contrast-safe colored accents on toolbar glyphs, including distinct accents for Input, 2D and 3D. Visible labels and a persistent selected surface identify the chosen segment. Localize labels, values, messages and tooltips in English and Russian. Show keyboard focus, pressed and persistent selected states. At narrow widths keep Stats reachable in the primary row and keep displaced actions accessible via a localized overflow control. Tooltips supplement accessible names. Player dimensions, selection and focus must remain stable while values refresh.

### Key Entities

- **Playtest session** owns the running world, input mode, pause, speed, mute, displayed frame and Inspector selection for one Studio launch.
- **Stats snapshot** associates frame cadence, measurements, scope and availability with one session and sampling interval.
- **Runtime selection** identifies a live entity in that session and supplies a read-only Inspector snapshot.
- **Presentation settings** hold the native window mode, requested size and measured game area where applicable.

## Success Criteria

### Measurable Outcomes

- **SC-001.** In native desktop Scene Play and local Window Play, a single Stats activation opens the panel. On a steady test run it produces a first live sample within two seconds and continues at a maximum of four visible updates per second. Controlled frame sequences produce the expected FPS and mean interval regardless of game speed.
- **SC-002.** With a known scene fixture, changing entity count, submitted game draws or active animations changes their matching Stats rows. Backend capability and paused tests show the documented availability states. With Stats closed, its render and sampling hooks perform no Stats-specific collection.
- **SC-003.** A deterministic fixture advances once per accepted step while paused, resumes without a wall-time jump, and advances at the selected rate under sustained load within the existing fixed-step budget. Mute and restoration work without changing a second audio source outside the session.
- **SC-004.** Frontmost 2D and 3D entities, a spawned entity, and empty space produce the expected live Inspector and indicator results. Cover inactive canvas, UI interception, scene transitions, resize, input release and Windows child termination.
- **SC-005.** Render and exercise desktop toolbar and panel states on Windows, macOS and Linux, including compact English and Russian layouts, display scaling, native window modes where available, unavailable values, keyboard focus, disabled controls and dropdown selection. Match reported game area to the native content measurement after resize.

## Assumptions

- This delivery covers Ada Studio's native desktop Scene Play and its local AdaScript Window Play. Browser, phone, remote AdaPlayer, visionOS, exported projects and unmanaged SwiftPM executable toolbars are outside this work item.
- The screenshots guide the feature and its interaction choices. Camera override and a second profiler are outside the proposed scope.
- Window presets apply to the standalone game window. Embedded Play follows the Studio canvas size.

## AdaEngine Design

### Ownership and constraints

Scene Play uses `EditorSceneViewportView`. Separate local AdaScript Play uses `EditorAdaScriptProjectRuntimeView` and `EditorGameWindowControls`. Reuse their runtime entry points and share playtest state and toolbar behavior. Keep the Windows child as the owner of the runtime, player UI and Stats collection, and extend its existing private session bridge for the Inspector or a supported Performance action. Keep the live entity list and existing session hot reload and game capture behavior in the accepted [Windows isolation design](../034-isolate-windows-play/spec.md).

Use the existing pause boundary in the application scheduler and preserve offline capture's separate fixed-clock contract. Reuse SceneView's completed image and matching presentation data for measurement and picking. Reuse the read-only Play inspector model and the viewport's relevant picking/selection primitives after verifying them against runtime data. Measure render counters at an applicable game-frame boundary. Existing per-pass GPU timings and prepared visibility counters can inform profiling, but they do not supply a complete frame's GPU time or issued geometry.

### Visual proposal

[Rendered toolbar and Stats proposal](proposal.png). The top shows embedded Play with the 3D gizmo, live Inspector and Stats open. Below are the separate player with paused 2D inspection and a narrow Russian window with its size dropdown open. The proposal uses Ada Studio colors, Open Sans and its bundled Material Symbols. The scene backdrops come from existing AdaEngine design assets, and the Stats values are examples. Review the proposal and this design together.

Proposal SHA-256 `e813f38d8474df406bc1243117cb7d360a33ca3759b8d53c74af43882eb4d892`.

### User documentation and evidence

Deliver `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioPlaytesting.md` for desktop Studio users. Link it from the Studio Guide and the AdaEngine DocC Topics, register it in `Documentation/DocCTheme/guides.json` for offline navigation, regenerate the Studio catalog with the existing script, and update the window-play instructions in Studio Debugging and the diagnostics preference description in Studio Build & Export.

Walk through the bundled `side-scroller-3d` example and a 2D playtest fixture. Show opening Stats, what its cadence and availability mean, pause and speed, silent play, picking a live object, hiding its indicator and testing a portrait game window. Run the walkthrough through shipped Play entry points, run the focused automation, verify the DocC article and links, generate DocC, and verify the regenerated offline Studio catalog.
