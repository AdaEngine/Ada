# Ogg Vorbis and per-source spatial audio

**Work item** 031-ogg-spatial-audio · Improvement · 2026-12-15 · Draft
**Branch** `codex/ogg-spatial-audio`

## User Scenarios & Testing

### US1 — Play an Ogg Vorbis asset (P1)

A game author adds an `.ogg` file to the project and assigns it to a scene sound using its existing asset path. The game plays the sound in a native build and in the exported Web Player.

1. Given a valid Ogg Vorbis file, when the scene starts or triggers the sound, then the audio reaches the output and supports the existing gain, loop and playback controls.
2. Given the same scene exported to the Web Player, when a normal browser gesture unlocks audio, then the packaged sound plays through the browser output.
3. Given an unreadable file or an unsupported codec in an Ogg container, when the game requests the sound, then it reports an audio load error, stays responsive and can play other assets.

### US2 — Hear a source in the game world (P1)

A game author puts a sound on an entity and uses the scene's audio listener. A source on the listener's left or right sounds louder in the corresponding stereo channel. For the same source at two distances along the same direction, the farther position sounds quieter.

1. Given an existing scene that omits the setting, when an off-center source starts automatically or through a play request, then the first audible buffer reflects the current source and listener poses.
2. Given a playing source and a stationary listener, when the listener turns to face the opposite direction, then the favored channel reverses without replaying the source.
3. Given a moving source or listener, when their positions change, then playback continues and the output follows their relative position.

### US3 — Play music and interface sounds without spatial processing (P1)

A game author disables spatialization on a source to hear the original channel balance regardless of source location or camera movement.

1. Given an explicit off setting, when a scene is saved and reloaded or a source path is replaced, then the source remains off.
2. Given a playing loop, when the author changes the setting during gameplay, then output changes between spatial and non-spatial modes while playback continues at its current position.
3. Given a non-spatial music track and a spatial effect using the same asset, when both play, then each keeps its own setting.

### Edge Cases

- A source with no transform uses the established engine fallback. The game remains playable when an audio device is unavailable.
- The current pose and setting apply when an asset finishes loading, including changes made while it was loading.
- Stereo panning is checked with a mono signal and a stereo output. The non-spatial path preserves the channel balance of stereo assets.
- Stop, restart and removal continue to follow existing playback behavior.

## Requirements

- **FR-001** Accept Ogg Vorbis `.ogg` assets through ordinary AdaAudio resource loading and playback. Use the same asset path in source scenes and exported Web Player packages. Retain support for existing native and browser formats on their current paths.
- **FR-002** Spatialization defaults to enabled for entity-bound game audio. A missing setting in previously saved `AudioSource` scene data resolves to enabled. Support explicit opt-out on each source for music, interface sounds and other playback that needs stable channel balance and gain.
- **FR-003** Preserve explicit off through scene round-trips and apply runtime changes to the current source without resetting its playback position, gain or loop setting. Expose the stored setting to authored scene data and gameplay code, including AdaScript component access.
- **FR-004** Use the current source position and listener position and orientation from the first audible buffer. Follow pose changes while playing. Non-spatial output is independent of those poses.
- **FR-005** Preserve existing intentional non-spatial playback, including UI or preview callers and explicitly configured benchmark music as applicable. Keep the existing listener ownership policy and use the listener selected by the game.
- **FR-006** Surface a recoverable load failure for corrupted or unsupported Ogg files. Successful extension recognition alone does not satisfy the playback requirement.

### Key Entities

- **Audio asset** — An encoded clip referenced by a project path. Several playback instances can share the asset.
- **Audio source** — An entity's playback settings and optional spatial processing. Its setting belongs to the source instance.
- **Audio listener** — The scene's point of audition, with position and direction.

## Success Criteria

- **SC-001** Verify actual playback of a genuine Ogg Vorbis fixture and a WAV fixture through the ordinary native resource path and through a packaged browser scene. Check that the Ogg asset is present in the export and that the browser emits non-silent audio after unlock. Exercise playback from file and in-memory asset bytes.
- **SC-002** Measure stereo output for both Ogg Vorbis and WAV. Opposite source positions produce opposite channel dominance with spatialization enabled. Turning the listener reverses channel dominance. A farther source has lower measured output than the same source at a closer distance along the same direction. Inspect the first audible buffer for a source starting away from the origin.
- **SC-003** Measure stable channel balance and gain for a non-spatial source at the same poses. Verify that a live off/on change preserves the playhead and that independent playbacks of one asset keep independent settings.
- **SC-004** Load a scene without the setting and round-trip one with explicit off. Verify current play, stop, autoplay and loop behavior and demonstrate a recoverable error for invalid Ogg data.

## Assumptions

- Ogg support covers Vorbis. Opus and other Ogg codecs are outside this improvement.
- Authors configure the setting through scene data, Swift and AdaScript. The existing Studio asset workflow and scene round-trip must preserve it. A new inspector control is outside this proposal.
- Stereo output is required to hear left/right separation. Existing audio-device availability and browser audio permission rules still apply.

## AdaEngine Design

This extends the positional playback contract in [ADR-0026](../../Documentation/ArchitectureDecisions/0026-scripted-asset-generation-and-autonomous-studio.md).
The [existing audio guide](../../Documentation/Audio.md) describes spatial behavior. The current backend creates
playbacks with spatialization disabled, so the proposed default affects what players hear in existing scenes.
Use the normal AdaAudio resource and mixer path across native runtimes and browser WASM. AdaAudio owns decoding,
per-playback state and source/listener updates. Web Player owns export packaging. A per-source setting allows
music and world effects in the same scene with independent playback. The existing miniaudio backend remains the
basis for spatial processing. Steam Audio, reflections, reverb, mixer buses and new SDK integrations are out of scope.

Collect native playback and offline mix evidence, build and test an exported browser scene, and validate both
native miniaudio wrapper targets on their applicable platforms. Record unavailable target checks as blocked.

Update [the audio guide](../../Documentation/Audio.md) for Swift and AdaScript game authors. Add a discoverable
Audio article under `Sources/AdaEngine/AdaEngine.docc/Articles` and link it from the Guides section of
`Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`. Cover Ogg Vorbis import and export, the legacy-scene default,
and how to keep music and interface sounds non-spatial. Build the Swift examples, compile or run the AdaScript
example against the production component, verify DocC generation and navigation, and exercise the documented
browser playback path.
