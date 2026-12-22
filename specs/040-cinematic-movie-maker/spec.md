# Feature Specification · Cinematic Movie Maker

- **Work item** `040-cinematic-movie-maker`
- **Created** 2026-12-16
- **Status** Draft for design approval
- **Requested outcome** Stage and render game footage from one Ada Studio workspace, with the same editable sequence available to agents. Use grouped, more legible toolbar controls and project-level export settings.

## User Scenarios & Testing

### Stage a shot in Studio (P1)

An author opens **Animation** for the current scene, selects a sequence, sets camera poses at different times, and chooses when to cut to a second camera. They arrange a character clip or scene cue and a sound on the same timeline. They check framing in the game camera preview and play the sequence to check action and sound.

1. Given a scene with two cameras, record two poses on the first camera and add a cut to the second. Scrubbing shows the interpolated first camera before the cut and the second camera at and after the cut. Undo restores the previous edit. Saving and reopening restores the sequence.
2. Given a keyed property, a character clip and a sound cue, play from the beginning. Each plays at its authored time. Merely scrubbing for framing does not execute game events or play sounds.
3. Given a narrow window, reach the same actions by keyboard or through grouped overflow. English and Russian labels, focus, selected states and tooltips remain readable.

### Render a playable take (P1)

An author sets export defaults under **Project Settings → Movie Maker**. In the Animation panel, **Preview** plays through the scene and **Render** starts an offline job using the chosen profile. They can select a smaller draft render or the final profile and open the resulting file from Studio.

1. Render the same sequence as a draft MP4 and a 4K MP4. Each contains the authored cuts, action and sound at the same sequence times. Changing a profile affects the next job only.
2. Select AVI with MJPEG and PCM or PNG frames with optional WAV. Produce the requested files and report their paths. Video output works without a separate user-invoked conversion step.
3. Given a render failure or cancellation, report the stage, retain the available take files, and allow retry without overwriting existing takes. An unavailable encoder gives a specific error, and PNG/WAV remains selectable.

### Stage, preview and render through automation (P2)

An agent creates or revises the same saved sequence, inspects selected frames and a draft clip, starts a final render, and reports the verified artifact. The author can open and revise the result in Studio.

1. Given a sequence created through documented automation, open it in Studio and move a key. Query it through automation and observe the revised key. A stale revision must not silently overwrite the Studio edit.
2. Start a render through automation, query status and request cancellation without a click or an active viewport. A subsequent successful job reports the actual output paths and media settings. A failed job never reports a completed clip.

### Edge Cases

- A deleted camera, missing asset, unsupported resolution and FPS combination, existing destination, or unavailable encoder yields a specific correction before a render can claim success.
- Beginning and ending keys, multiple events at one time, and exact cut frames have defined ordering. Moving the playhead backwards and playing again does not carry stale simulation state into the take.
- The author may close the Animation panel while a job runs. Closing the workspace cancels and finalizes available output. Concurrent attempts for the same workspace and destination are rejected without overwriting a take.
- An existing project opens without migration prompts. Existing scene and project recording from Movie Maker remains available, including the Swift project's Scene Play route.

## Requirements

### Functional Requirements

- **FR-001** Extend the scene context of the desktop Animator as the **Animation** panel for this workflow. It contains a sequence selector, transport, playhead, tracks, key editing, camera preview, and a visible **Render** action. Existing scene position and scale editing remains available, and model/bone authoring remains in its asset context.
- **FR-002** Save a project-relative sequence with a scene reference, duration, and stable bindings. Support interpolated camera position, rotation and field of view, discrete camera cuts, authored animation clip starts, and timed sound and scene cues. Include current-pose key insertion, per-key value and timing edits, undo/redo, and reopen. Only the active shot camera controls cinematic output unless a scene's authored camera explicitly composes overlays.
- **FR-003** Studio preview, render and automation use the same timeline and bindings. Framing scrubs evaluate camera state without side effects. Playback and offline recording start from initialized state and deliver cues once in authored order. Use sequence time for camera and cues. A job that varies render rate keeps their timings to within an output frame. Game logic that uses external time, nondeterministic input or networking retains its own repeatability constraints.
- **FR-004** Add **Project Settings → Movie Maker** with shared defaults for output format, resolution, FPS, video quality where applicable, game audio, and output folder. Offer **Draft** at 1280×720 and 30 FPS and **Final** at 3840×2160 and 60 FPS as starting profiles. Allow custom settings and check encoder capability before rendering. Job-local names and profile selection never silently replace the saved project defaults.
- **FR-005** Deliver MP4 (H.264/AAC), AVI (MJPEG/PCM), and PNG sequence with optional WAV. An encode job runs from the same Studio action as capture. Validate the output before presenting it as complete. Provide an actionable local encoder setup path. Keep completed frames available on failed or cancelled jobs where capture produced files, and report status, progress and output path consistently.
- **FR-006** Support 4K at 180 FPS through the offline frame output with synchronized 48 kHz audio. Allocate audio samples from cumulative timeline position so a nonintegral sample count per frame does not accumulate drift. Offer encoded high-FPS combinations that the selected encoder supports and explain unsupported combinations before recording. Keep render quality and render speed independent in status and settings.
- **FR-007** Provide documented CLI and desktop agent commands that read and modify saved sequences, resolve project render profiles, render selected frames or a draft, start an offline job, check status, and cancel. Use the same validation, revision checks and render entry point as Studio. Return actual output metadata, errors and paths for human inspection.
- **FR-008** Group the desktop controls in place: Run/Debug/Stop, Movie Maker/Animation, viewport selection and transform, viewport snapping/view, and timeline transport/key actions. Apply larger and heavier bundled Material Symbols to the affected icon groups, starting at an 18 pt icon in a 30–34 pt desktop control. Keep readable borders and visible hover, pressed, keyboard focus, disabled and persistent selected states. Preserve existing actions and shortcuts. Prioritize a visible Run, Animation, and Render route when labels or groups move into overflow.

### Key Entities

- **Cinematic sequence** An editable scene-bound asset with stable camera and entity bindings, tracks, keys and a playback duration.
- **Movie profile** Versioned project defaults for draft and final output, with validated per-job options.
- **Render job** A resolved sequence and profile revision, a unique output destination, progress, completion status and verified take artifacts.

## Success Criteria

### Measurable Outcomes

- **SC-001** Stage and replay a single eight-second 3D fixture with a camera move, hard cut, character clip or scene cue, and audible cue through the native Animation panel. Save, reopen, edit a key and repeat through the documented automation path. Compare representative camera frames and cut times across editor and automation output.
- **SC-002** For an eight-second, 3840×2160, 60 FPS MP4, verify 480 video frames and audio aligned with the authored cue to within one video frame. Verify AVI reports MJPEG with PCM when audio is enabled and verify PNG/WAV frame dimensions, frame count and audio duration. Measure render, readback, file writing, encode and disk use for the same fixture.
- **SC-003** Record a one-second 3840×2160, 180 FPS segment with 180 valid frames and 48,000 stereo sample frames. Check time and sound alignment across the fractional per-frame sample distribution. Include a short preflight failure case for an unsupported encoder configuration.
- **SC-004** Verify grouped controls, project settings, timeline and render status in the staged native app on Windows, macOS and Linux. Check English and Russian, normal and narrow layouts, supported themes and text scaling, pointer states, keyboard-only navigation, long paths, empty state and errors. Attach runtime screenshots and report platform coverage explicitly.

## Assumptions

- “AV MGPack” refers to the AVI/MJPEG footage option shown in the Godot reference. MP4 is the proposed default delivery format. PNG/WAV is the optional frame master and works without an encoder.
- The first delivery targets desktop Studio projects with existing renderable scenes. Arbitrary external games, live manual gameplay capture, multi-scene nonlinear editing, browser and mobile authoring, cloud rendering, and HDR masters are follow-up capabilities.
- Built-in scene components and supported AdaScript project play are the initial authored-sequence paths. A standalone Swift game with custom plugins can integrate the engine Movie Maker in code. Keep the existing `.png` recording settings readable and offer their values when a legacy project first opens the new settings.
- Examples use keyboard and pointer. The visual scope covers the desktop toolbar groups above. This design takes the functional grouping and icon weight from the supplied references and uses Ada Studio's theme, proportions, labels and bundled assets.

## AdaEngine Design

### Visual proposal

The [rendered proposal](visual-proposal.png) shows grouped desktop controls, the scene Animation panel, project-level codec settings and job feedback. The camera preview sits above the timeline. Transport and key actions stay together on the left, while the profile indicator and Render stay together on the right. The Movie Maker shortcut brings the scene Animation panel into view. Project Settings owns profile defaults and Start/Cancel and Open Movie stay with the job. The image is a design mockup. Production uses AdaUI and the existing desktop editor controls.

### Ownership and trade-offs

| Area | Proposed owner |
| --- | --- |
| Authoring | Ada Studio owns the [scene Animator](../../Editor/Sources/AdaEditor/UI/Editor/EditorAnimationPanel.swift), project setting page, toolbar layout, scene binding picker and preview. Reuse animation sampling, key editing and timeline input where their contracts match. |
| Playback and capture | Share sequence evaluation between the editor scene preview and the existing fixed-step `MovieMaker` runtime. Reuse current Play scene preparation and offline camera/audio capture. Keep timeline duration and output rate independent. |
| Output | Start with the existing PNG/WAV take and a separate local FFmpeg process for MP4 and AVI/MJPEG. Capture artifacts decouple retryable encoding from rendering. Measure the extra disk I/O. Use the result to decide whether to add a bounded direct pipe later. Document size and compatibility limits observed with the selected encoder. |
| Automation | Desktop Studio CLI and MCP call the same job engine as the panel with structured args and explicit project-relative asset paths. Capture pins the sequence and profile revision at start. Resolve the host encoder separately from shareable project profiles. Use the [editor process runner](../../Editor/Sources/AdaEditor/Tooling/EditorProcessCommand.swift) with structured arguments, report diagnostics, and validate the artifact before publishing its final path. |

### User documentation and evidence

- Substantially update [Movie Maker in Ada Studio](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioMovieMaker.md), [Movie Maker](../../Sources/AdaEngine/AdaEngine.docc/MovieMakerGuide.md) and the CLI guide to cover the shared sequence, settings, formats, prerequisites and automation. Keep them discoverable through the DocC Topics, Studio Guide and offline Studio help.
- Walk the eight-second fixture through Studio and CLI using the documented steps. Include the encoder-free option, cancelled-output behavior and an example 4K/180 settings check. Run the existing DocC build, documentation links and Studio bundled guide checks. Supply media metadata, preview captures and benchmark results to independent review.
