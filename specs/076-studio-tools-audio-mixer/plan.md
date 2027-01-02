# Implementation Plan — Studio Tools and Audio Mixer

**Date** 2026-12-28 · **Specification** [approved design](spec.md)

## Summary

Add project audio routing and source pitch to AdaAudio, a dedicated Tools dock to the desktop workbench, and structured agent operations for Audio Mixer, Shader Editor and Terrain. Use the existing authoring and rendering paths for inspection, edits, preview and diagnostics.

## Technical Context

- Swift 6.2 language mode. Use the repository toolchain through `ada_tool.py` and SwiftPM's root engine package and separate `Editor` package.
- AdaAudio uses miniaudio for device playback, the web PCM bridge and offline rendering. Route audio through that backend. Avoid file operations, locks owned by Swift application code and allocation inside the audio callback.
- Store the versioned project mixer at `@res://Audio/ProjectMixer.adamix` in the project assets. Use normal resource loading and package inclusion. Scene components persist a bus identifier and pitch controls with legacy defaults. Mixer changes are validating project asset transactions.
- Desktop Ada Studio owns the AdaUI dock and audio editor. Existing localization catalogs provide English and Russian. Existing shader/terrain sessions continue to own edits. Project agent tools reuse Studio transaction and permission paths.
- Exercise Windows Studio, the native test output and web/offline audio paths. Record unavailable target evidence through the repository's validated channels.

## Constitution Check

The design approval binds the reviewed revision. Keep edits in the owning target, preserve unrelated work and use existing document and resource behavior. Red, Green and Refactor exercises use real project resources, document models and the audio rendering path. Platform blockers remain explicit. Use the included rendered proposal as the Studio baseline and obtain independent review against the final snapshot.

## Project Structure

```text
Sources/AdaAudio/                    Mixer model, playback and backend integration
Tests/AdaAudioTests/                 Headless signal and asset tests
Tests/AdaEngineTests/                Scene audio component compatibility tests
Editor/Sources/AdaEditor/UI/Editor/  Tools dock, mixer and authoring entry points
Editor/Sources/AdaEditor/Agent/      Project agent tool catalog and execution
Editor/Tests/AdaEditorTests/         Workbench and project authoring tests
Sources/AdaEngine/AdaEngine.docc/    Studio and runtime guides
```

## Design and Integration

1. Establish observable routing and pitch behavior from the existing offline renderer. Validate graph topology and saved settings before applying them. Maintain per-server bus state, keep active sounds attached during route updates, and publish levels from the mixer instead of the editor. Keep snapshot interpolation and category gain independent.
2. Introduce a stable Tools selection in the desktop lower dock. Move shader entry points and Terrain navigation to Tools. Preserve focused Shader Graph asset editing, Build/Animation access, shader drafts and safe terrain gesture transitions. Render the mixer with the same model the inspector and agent use.
3. Expose read and apply operations through the desktop Studio agent. Discover active capabilities, resolve explicit project assets or scene entities, validate revisions and dispatch to the owning editor history. Integrate with native chat and its local MCP path where the tool is advertised.
4. Verify reload, undo and observable runtime changes before completing the docs. Record exact task-owned files using `scope` before edits and update this implementation record as actual production/test paths are established.

See [research](research.md), [data model](data-model.md), [authoring contract](contracts/authoring.md) and [verification scenarios](quickstart.md).

## AdaEngine Validation

- Focused engine suites cover actual offline playback, legacy decoding, routing edits during playback, levels, pitch changes and snapshots. Run through the root package with the pinned selected Swift executable. When build-cache compatibility fails, retry with an isolated scratch path.
- Focused editor suites cover real project documents, Tools navigation and the same authoring operations used by native chat. Extend the existing authoring dock and MCP coverage. Validate native rendering and input through the desktop workbench, checking EN/RU and narrow widths.
- Run the relevant runtime via `ada_tool.py`, verify the packaged asset on web and check offline output. Exercise a real project with source routing, a shader change and a bounded terrain edit.
- Declare the approved article and navigation paths using `documentation`. Run the DocC guide check and offline documentation generator and check. Use the development and TDD evidence in the complete Review stage, follow it with an independent reviewer, then verify Done.
