# Feature Specification: Studio Tools and Audio Mixer

- **Feature** `076-studio-tools-audio-mixer`
- **Created** 2026-12-28
- **Status** Draft for approval
- **Input** Add the proposed Audio Mixer, gather Audio Mixer, shader authoring and Terrain in a dedicated Tools section, and let Studio's agent configure all three.

## User Scenarios & Testing

### User Story 1 — Open authoring tools from one place (P1)

As a Studio user editing a scene or a script, I can open Tools from the left rail and switch between Audio Mixer, Shader Editor and Terrain in the lower dock. The central editor or viewport stays visible.

**Independent test.** From a script, open Tools, switch to Shader Editor and then to Terrain. Open Build and return to Tools. Verify the last tool and its context are restored when valid. From a terrain scene, invoke **Edit Terrain** and check that it opens Tools on Terrain. Close Tools during a brush gesture and verify that the gesture is canceled and ordinary viewport selection resumes.

### User Story 2 — Mix a game and vary a recurring sound (P1)

As a game creator, I can set music and effects volumes independently, route a footstep to a bus and vary its pitch. I can make the effects sound muffled underwater while my interface remains clear.

**Independent test.** Route background audio to Music, footsteps to SFX and a menu click to UI. Play the scene, change Music gain, audition SFX with Solo, and check each bus and Master meter. Set footstep pitch to `1.00×` with `±5%` variation. Create Normal and Underwater snapshots. Transition to Underwater over half a second and verify the SFX filter affects the footstep while the UI signal remains the same. Save and reopen the project and exercise the same settings in the game runtime.

### User Story 3 — Delegate configuration to the Studio agent (P1)

As a game creator, I can describe the result I want in Studio chat. The agent can locate the relevant project resources, apply valid edits, verify the result and report the changes without requiring me to operate the controls.

**Independent test.** In a sample project, ask the agent to route footsteps to SFX with `±5%` pitch variation, change an exposed frost shader parameter and generate hills with a named seed on a chosen heightfield. Verify the audio settings, material preview and terrain in Studio. Save and reopen the project. Undo an agent edit through the owning editor history and verify the prior state. Repeat validation with an invalid shader, a stale scene revision and an unsuitable terrain target.

### Edge Cases

- Tools stays reachable with a script, asset or scene active. Terrain explains how to open a scene and select or create a terrain when a target is missing. Browsing the dock never starts a stroke.
- Renaming a bus preserves source and snapshot references. Deleting a referenced bus shows its dependencies and requires an explicit replacement in the same edit. Invalid routes and cycles leave the active mix intact.
- Legacy projects and scenes retain existing audio behavior. A scene with an unresolved bus identifier plays that source through Master and surfaces a diagnostic. Opening an authoring panel never starts playback by itself.
- A stale agent request, invalid shader, incompatible terrain operation or failed save returns an actionable result. The previous working result and unrelated unsaved edits remain available.
- When no audio is playing or when output is unavailable, the mixer remains editable and meters indicate silence or unavailable output.

## Requirements

### Functional Requirements

- **FR-001 — Tools dock.** Add a localized Tools item beside Build in the desktop left rail. It opens one resizable, collapsible lower panel with Audio Mixer, Shader Editor and Terrain. Restore the last selected tool and relevant document or scene context while still valid. At compact widths, preserve access to every tool. Build retains its shortcut and diagnostics, and Animation remains available through its existing entry points. Opening Tools does not change the active document.
- **FR-002 — Existing authoring.** Place the current shader editor in Tools. Opening a supported shader asset or choosing **Edit shader** opens the correct Tools tab with the existing source, preview, diagnostics and save behavior. Shader Graph keeps its asset workspace and is reachable from the shader tool. Terrain uses its existing authoring panel and retains its viewport and inspector entry points. Leaving Terrain disarms editing and cancels an unfinished gesture. Reopening retains valid settings and requires an explicit Edit Terrain or Vegetation action to arm a new gesture.
- **FR-003 — Mixer routing and controls.** Provide a project mixer with Master as the output and Music, SFX and UI as the initial example buses. Users can create and rename buses, choose a parent bus, remove a bus with reference handling, set gain in dB, mute and audition buses with Solo. Parent chains terminate at Master. Show stereo levels measured from the real signal. Solo is a session audition control. Gain, mute, routes and effects are authored settings. A new or legacy source with no assigned bus routes to Master.
- **FR-004 — Source pitch.** Expose pitch on the playback controller, scene component, Studio inspector and supported scripting surfaces. Pitch is a positive playback-rate multiplier and controls both speed and pitch. Default pitch is `1.00×`. An optional percentage spread selects a multiplier once for each play request, with zero variation by default. Editing base pitch applies during playback without choosing a new random value. Changing a bus or mixer setting does not restart a playing sound. Existing stop, pause, looping and spatial behavior remains available.
- **FR-005 — Effects and snapshots.** A bus can host a bypassable low-pass filter with an editable cutoff. Named snapshots capture authored bus gains, mute and effect state and can be applied immediately or over an explicit duration. Snapshot transitions preserve source routing and player volume settings. Document and demonstrate the transition on SFX and the unchanged UI bus. The runtime exposes independent controls for player category volume and authored snapshot gain.
- **FR-006 — Audio authoring and runtime parity.** The inspector exposes audio bus, pitch and pitch variation using the same project and scene values read by the mixer and agent. Play, packaged game paths and offline audio rendering consume the same audio settings on supported AdaAudio targets. Export includes the project mixer where applicable. Desktop Studio is the initial authoring surface. Existing web and mobile Studio layouts keep their current controls.
- **FR-007 — Agent audio operations.** Studio's project agent can inspect buses, levels or their availability, routes, source settings, effects and snapshots. It can configure buses and gain, route sources, set pitch and spread, configure low-pass, and create, update and apply snapshots. It can verify the written settings and use the owning preview or runtime diagnostics when available.
- **FR-008 — Agent shader operations.** The agent can locate and inspect supported shader source files, graph assets, material bindings and exposed parameters. It can create or edit supported shader source and graph assets, compile or bake them, apply valid assets to compatible targets, set parameters and read diagnostics. An invalid edit cannot replace the last usable preview or cooked output. Existing rules for incompatible parameter changes and dirty shader documents apply.
- **FR-009 — Agent terrain operations.** The agent can identify a target by scene and terrain identity, inspect its backend and supported operations, create a terrain, set generator and brush parameters, generate a heightfield, apply compatible bounded sculpt, material and vegetation edits, and configure compatible mesh joining through the terrain authoring path. Geometry-changing operations specify their affected area or target, and procedural operations report their seed. Results identify the terrain, committed files or scene revision, warnings and pending work if any.
- **FR-010 — Shared mutation rules.** The agent uses Studio's existing permission model and the same project, asset and scene services as the panels. Edits take explicit project-scoped targets and expected revisions where needed. Writes validate before committing and compose into an undoable edit in the owning history. A rejected request leaves that operation's authored state intact. The UI refreshes committed values without stealing focus. The agent can re-read the resulting state and distinguish an applied change, a pending rebuild and a failed operation.
- **FR-011 — Workspace accessibility.** Use Studio's theme, existing fonts and Material Symbols, localized English and Russian labels, keyboard navigation, accessible names for faders and icon buttons, visible focus and updated selected states. Preserve action access on narrow desktop windows and with enlarged text. Keep document drafts and valid settings when changing tool or collapsing the dock.

### Key Entities

- **Tools dock selection** holds the selected tool and the relevant workspace or scene context.
- **Project mixer** owns bus identities and names, parent routes, gains, mute, effect settings and named snapshots. Source references use stable bus identity.
- **Audio source** owns its clip, bus, playback settings, pitch and optional random variation. A playing instance owns its selected pitch variation.
- **Agent authoring request** describes an operation, the target asset or scene entity and its expected revision when needed. The result identifies the applied state, diagnostics and verification status.

## Success Criteria

### Measurable Outcomes

- **SC-001** From a script or scene on desktop, open each named tool with at most two selections from the rail. Navigate to Build and back without losing tool context or draft edits. Verify keyboard and pointer access, English and Russian, narrow and standard windows, and an empty Terrain context.
- **SC-002** In a controlled offline mix, changing Music gain by `−6 dB` reduces Music amplitude to about 50% and preserves SFX and UI at their previous levels. Meter values track the actual output. Tests cover mute, solo, rejected cycles, source routing changes during playback, legacy defaults and save/reopen.
- **SC-003** A fixed tone at `1.05×` plays at approximately 105% of its original frequency and consumes source frames at the corresponding rate. Repeated footstep requests stay within their selected spread. A timed low-pass transition measurably attenuates upper frequencies on SFX and preserves the UI signal. Exercise representative native output and web runtime, plus the shared offline rendering path.
- **SC-004** A Studio agent completes one audio change, one shader compile and assignment, and one terrain edit in a real project with no manual control interaction. The editor displays the committed results. Undo and reopen are exercised. Invalid, stale and unsupported operations return diagnostics and preserve the last working content.

## Assumptions

- The left-rail placement follows the supplied desktop workbench screenshot. The new Tools entry is adjacent to Build and uses the existing lower dock. This revises the navigation portion of the [Terrain and Animation dock design](../063-studio-authoring-dock/spec.md).
- The previous interactive mixer mockup establishes the starting visual direction. The default saved mixer begins with Master. The visible Music, SFX and UI buses are the suggested starting layout for a new configured mix. Legacy projects acquire that layout only through an explicit authoring action.
- The Studio agent means the project-scoped agent in the desktop editor. It can perform equivalent supported authoring operations from chat without driving pointer or keyboard events. Existing permissions and workflows apply to saves and incompatible shader changes.
- This design covers category mixing, source playback pitch, a low-pass filter and snapshots. A free-form audio node editor, pitch shifting that preserves duration and new terrain or shader algorithms are outside this release.

## AdaEngine Design

- **Ownership.** The desktop workbench owns the rail and dock presentation. `AdaAudio` owns runtime routing, pitch, filtering and mixing over the existing backend. Studio owns authored project configuration, editing history and agent integration. Shader and Terrain continue to use their existing authoring services.
- **Routing choice.** A bus hierarchy with one parent per bus supports volume groups and straightforward validation. A free-form graph would add branching routing and node editing beyond the current workflows. A separate Tools rail item reuses the established dock and keeps compiler and build information easy to find.
- **Platform and audio constraints.** Target the existing desktop Studio platforms where the corresponding tools are supported. Validate the underlying audio paths used on native and web, and in offline rendering. Audio processing must keep disk access, project serialization and UI mutation off the audio callback.
- **Visual proposal.** [Tools dock with Audio Mixer](tools-dock.png) shows the placement beside Build, the three tool tabs and the mixer with its inspector. The screenshot uses sample project content and simulated meter levels for review.
- **User documentation.** Add `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioAudioMixer.md` for desktop Studio users. Link it from the Studio topics in `AdaEngine.md` and `StudioGuide.md`, and add it to offline navigation through the existing guide mapping. Update `StudioShaderEditor.md`, `StudioTerrain.md`, `SceneAuthoring3D.md` and `StudioAgentCatalog.md` for navigation and agent capabilities. Update `EngineAudio.md` with runtime routing, pitch and category volume usage.
- **Verified example and checks.** Use a redistributable sample scene with music or ambience, a footstep and UI cue, a shader and a heightfield. Walk through opening Tools, routing, audition, snapshot switching and a single agent request across all three tools. Validate DocC links, the offline guide catalog, the sample in Studio and the packaged audio behavior before independent review.
