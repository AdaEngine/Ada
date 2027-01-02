# Implementation Plan: Native runtime extensions

**Work item** `077-native-runtime-extensions` | **Date** 2026-12-28 | [Approved specification](spec.md)

## Summary

Implement one Windows x64 game-process loader for independently built DLL packages. A native ZIP installs under `extensions/<id>/`. The project pins it, the workstation approves its content, and AdaScript imports a declaration-backed API. Window Play and portable export share runtime validation and invocation.

## Technical Context

- Swift 6.2 language mode with the repository's pinned Windows toolchain, Gravity and Swift Testing. Publish a small C11 ABI header.
- AdaScriptCompilerCore owns API metadata and generated modules. AdaScripting owns the game session and C bridge. Editor owns ZIP, pinned project selection, approval, UI and exported files.
- Install project state in `.ada/native-extensions.json`. Store local approval separately using the existing Studio machine-preference path pattern. Snapshot checked binaries and data once per game process.
- Gate executable loading on Windows x64. Reject native extension projects on unsupported game paths with an actionable diagnostic. Keep ordinary projects and feature 075 on their existing paths.
- Use bounded archive and interface data. Calls dispatch by package and method rather than loading or parsing libraries per call.

## Constitution Check

Design approval covers the user-requested `extensions/<id>/` correction. Work happens in an isolated worktree. Keep target boundaries, Swift Testing, localizations and the approved Studio proposal. Use real package/project fixtures for Red, Green and Refactor, and collect independent review plus available Windows evidence. Required unavailable platforms remain blocked in the release evidence.

## Source and evidence ownership

- `Sources/CAdaNativeExtension/` and `Package.swift` define the C boundary and Windows loader.
- `Sources/AdaScriptCompilerCore/AdaScriptNativeExtensionAPI.swift` is the metadata-to-AdaScript projection.
- `Sources/AdaScripting/AdaScriptNativeExtensions.swift` and the existing annotated runtime bind and dispatch session calls.
- `Editor/Sources/AdaEditor/StudioTools/EditorNativeExtensions.swift` owns the package store and trust. Use the existing ZIP picker. Mount the approved controls in Runtime settings.
- The portable project builder, Gravity workspace, Window Play, and Windows export consume validated extension state. Runtime reload uses the initial session's selection.
- `Tools/NativeExtensions/` provides independent C examples and a ZIP builder. The module-specific test suites cover the package, static declaration and live native paths.
- Add a lasting ADR and the DocC article `StudioNativeRuntimeExtensions.md`, navigation and regenerated offline catalog. Document and run the reference examples.

## Design Gates

[Research](research.md) fixes module and ABI tradeoffs. [Data model](data-model.md) defines project, approval and process state. [Package and ABI contract](contracts/native-extension-v1.md) defines the author interface. [Quickstart](quickstart.md) defines the Windows validation. [Tasks](tasks.md) orders scope, verification and review.
