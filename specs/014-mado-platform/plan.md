# Implementation Plan for the Mado Platform Migration

- **Branch** `codex/mado-platform`
- **Date** 2026-12-06
- **Specification** [Approved migration design](spec.md)

## Summary

Make Mado the native window and event source while retaining Ada app updates, public input APIs and SAGA presentation. Use its thread-owned loops on desktop and preserve the existing Android and browser hosts. Bring up desktop and verify parity before completing the hosted integrations.

## Technical Context

AdaEngine uses Swift 6.2 language mode and SwiftPM. The Windows host uses Swift 6.3.1. Linux and WASM use the pinned toolchains in `Tools/ada-toolchain.json`. Dependencies are Mado, the existing SAGA render backends, the Android activity bridge and JavaScriptKit. Existing project and scene formats are sufficient. Swift Testing covers regressions in the app or platform path and packaging tests cover the existing tools.

The target configurations are Windows, Linux X11, Linux Wayland, Android and WASI browser. Apple and headless configurations receive compatibility checks. A native event or timer must wake processing without a per-window simulation pass. Rendering still follows each Ada window's drawable state and the application's pacing policy.

## Constitution Check

The design has explicit approval. Platform APIs are owned by AdaPlatform and native backend fixes by Mado. Rendering and window teardown stay within the existing render contracts. The plan includes test evidence from production paths, a discoverable user article, real runtime checks and independent review. Public API and Studio appearance remain within the approved design.

## Project Structure

- `Package.swift` and `Package.resolved` select the Mado dependency. Mado's accompanying changes use their own worktree.
- `Sources/AdaPlatform/Mado/` provides desktop thread, wake and window adapters. `Sources/AdaPlatform/Windows/` and `Sources/AdaPlatform/Linux/` wire desktop lifecycle and services.
- `Sources/AdaRender/RenderSurface.swift`, `Sources/AdaRender/RenderEngine.swift` and `Sources/AdaRender/Backends/SAGA/` bridge Wayland and defer native destruction until presentation retires.
- `Sources/AdaPlatform/Android/`, `Sources/CAndroid/`, `Sources/AdaPlatform/Web/` and `Plugins/AdaWebExportPlugin/` integrate native-activity and browser host event delivery.
- `Tests/AdaPlatformTests/` verifies platform entry points and rendering lifecycle. `Sources/AdaEngine/AdaEngine.docc/` contains the user guide and navigation.

Register exact files with the contribution runner as each slice enters implementation. See [subsystem research](research.md), [state and lifetimes](data-model.md), and [host contract](contracts/window-hosting.md).

## AdaEngine Validation

Use the isolated SwiftPM build directory and record behavioral failures and successes with `check_contribution.py tdd`. Start with a native-window regression test exercising the existing manager entry point and then verify wake, routing, presentation and surface retirement. Use the existing Windows and Ubuntu Swift workflows, Windows Studio distribution check, required Apple coverage and Android/WASM tooling. The [runtime matrix](quickstart.md) defines the user scenarios and evidence. Run `spec-kit review` for current-snapshot evidence and hand the report, approved spec and final source changes to an independent reviewer.

Add `Articles/Developers/WindowingAndInput.md` and its link from `AdaEngine.md` under `Sources/AdaEngine/AdaEngine.docc/`. Build and run the article's sample through the normal standalone app path and run the documentation build.
