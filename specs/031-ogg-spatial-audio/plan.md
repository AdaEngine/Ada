# Implementation plan for Ogg Vorbis and per-source spatial audio

**Branch** `codex/ogg-spatial-audio` · **Date** 2026-12-15 · [Approved specification](spec.md)

## Summary

Enable miniaudio's built-in stb_vorbis adapter in the native and WASI implementation units. Route Ogg through the existing file and asset bytes paths. Add per-playback spatial control to AdaAudio and preserve it in AudioSource scene data. Apply source and listener world poses before playback and update them during play. Accept Ogg in the existing Web Player export manifest.

## Technical context and constitution

Swift language mode 6.2, Swift Testing, existing SwiftPM module boundaries and miniaudio C compilation units. AdaAudio owns the mixer and the component. StudioCore/Editor and the Web Player keep their existing scene and asset transport. Preserve standalone/global playback behavior and windowless audio support. Use scheduled ECS ordering and miniaudio's existing synchronized setter. Update the audio guide and DocC navigation. Review in a separate context after convergence and current validation.

## Project structure

- `Sources/miniaudio/` and `Sources/miniaudioApple/` compile the same upstream decoder activation.
- `Sources/AdaAudio/` owns resource support, listener poses, playback settings and scene compatibility.
- `Sources/AdaScriptCompilerCore/AdaWebPlayerAsset.swift` validates packaged assets.
- `Editor/Sources/AdaEditor/EditorAudioSourceComponentDescriptor.swift` decodes scene payloads, with the existing inspector layout.
- `Tests/AdaAudioTests/`, `Tests/AdaEngineTests/AudioSourceTests.swift`, `Tests/AdaScriptCompilerCoreTests/AdaWebPlayerTests.swift` and `Editor/Tests/AdaEditorTests/EditorAgentMediaGenerateTests.swift` own regression coverage.
- Exact file scope is registered with the runner before edits and expanded when additional material paths are discovered.

## AdaEngine validation

Run Red, Green and Refactor with isolated SwiftPM scratch, using filters for the actual playback, scene, compiler/export and editor serialization tests. Render PCM to measure first-buffer and sustained channel energy, gain and continuity. Use a short generated Vorbis fixture with reproducible provenance. Keep Windows native, Apple wrapper and WASI checks explicit. Run a packaged browser audio smoke with an unlock gesture and audible-output evidence. Use the runner review profile and retain logs for tests and platform, runtime, dependency and documentation evidence. Capture missing environments as blocked. Review the final change independently after convergence.

Update the canonical `Sources/AdaEngine/AdaEngine.docc/Articles/Guides/EngineAudio.md` guide and link to its published URL from the root `README.md`. Add `Sources/AdaEngine/AdaEngine.docc/Articles/AudioPlayback.md` and link it from `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`. Verify guide links, Swift/AdaScript examples and the DocC generator.
