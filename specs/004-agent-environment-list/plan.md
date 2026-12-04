# Implementation Plan: Agent Argument and Environment Lists

**Date** 2026-12-02

**Approved spec** [Agent Argument and Environment Lists](spec.md)

## Summary

Replace the two ACP text inputs with inline Studio list controls. Give each draft row a stable identity, keep the saved argument array and environment map, and validate both before one save. Preserve existing agent launch behavior and field contents.

## Technical Context

- Swift 6.2 language mode and native AdaUI in the separate Editor package.
- Keep environment and arguments in the existing app-wide settings store. Sorting saved environment names and retaining argument order apply when the draft loads.
- Main-actor draft and view bindings update rows by identity. Request focus using AdaUI's mounted view proxy. Use the existing settings viewport and theme for small layouts and scroll visibility.
- Keep agent launch, configuration serialization, and mobile/browser paths on their current contracts.

## Constitution Check

Human approval is recorded against the reviewed English spec. The approved visual covers the existing native panel. The design needs no schema migration, new dependency or public API. Scope includes a test and user guide update.

## Project Structure

- `Editor/Sources/AdaEditor/Agent/EditorAgentSettingsStore.swift` owns the draft and produces launch settings on valid input.
- `Editor/Sources/AdaEditor/Agent/EditorAgentViewModel.swift` connects validation, focus, and existing Save behavior.
- `Editor/Sources/AdaEditor/UI/Editor/EditorSettingsWindow.swift` mounts the two lists. `EditorAgentConnectionLists.swift` owns the controls.
- `Editor/Sources/AdaEditor/Assets/Localization/en.json` and `ru.json` carry labels, errors and help.
- `Editor/Tests/AdaEditorTests/EditorAgentGlobalSettingsTests.swift` checks the mounted settings and save path. Update the existing settings regression in `EditorAgentTests.swift`.
- `Editor/Documentation/AgentCatalog.md` with links in `Editor/Documentation/EditorGuide.md` and `Editor/Documentation/AgentGuides/agent-tools.md` document and link the existing way to launch ACP.

## AdaEngine Validation

Run a focused Windows Editor Swift test with the required Gravity override and a known-compatible scratch cache. Capture Red for the mounted add controls before changing production code. Preserve test content across Green and Refactor. Add persistence and validation coverage for old settings, duplicate names, exact arguments and atomic saving. Use controlled process validation for launch arguments. Run Studio localization checks, guide freshness, and the Ada Editor review profile. Use Windows and macOS native settings renders for normal and narrow layouts, checking English, Russian, keyboard focus, tooltip, hover, pressed, empty and validation states. Capture unavailable platform or runtime checks as blocked. Verify the guide example against the actual settings and launch path. Provide the fresh evidence and approved visual to an independent reviewer.
