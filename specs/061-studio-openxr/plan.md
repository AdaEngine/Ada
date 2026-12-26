# Implementation Plan: Studio Android OpenXR

## Summary
Use existing project settings, device menu and Android export boundaries. Keep the two actions separate. Install uses ADB directly. Run requires an immersive entry, the selected scene and fresh readiness evidence.

## Technical Context
Swift 6.2 language, Windows Swift 6.3.1, WSL Swift Android 6.4 and native macOS host. Build on local 059 engine and SAGA. Reuse Android tool discovery and the staged SDK. See [visual](preview.png).

## Constitution Check
Approval recorded against the reviewed spec. Register owned paths and Red, Green and Refactor evidence for behavior. Keep unrelated work isolated. Validate actual packaging, staged controls and device behavior separately. Block release on missing prerequisites.

## Project Structure
- FR-001,007: EditorAndroidTools, EditorViewModel+Android and destination menu share target identity and cancellation. Revalidate serial and ABI.
- FR-002,008: ProjectSystem, settings view model and tree store optional top-level options using existing Save, localization and themed controls.
- FR-003,004: Swift exporter, WSL worker, Tools/Android and native runtime share profile and input flags in the produced binary. Stage verified SDK inputs.
- FR-005,006: Generated AdaScript entry loads game assets, scene, native script runtime and plugins into one immersive host. Swift requires an explicit entry. Exercise both through Studio exports.
- Guides StudioAndroid.md, StudioBuildExport.md and OpenXRVR.md under Sources/AdaEngine/AdaEngine.docc/Articles explain installation and both examples with navigation via AdaEngine.md and offline catalog. Check guides, DocC, example builds, device runs and UI.

## Complexity Tracking
Keep project settings independent of active target. Separate optional SDK and startup paths protect ordinary builds. Do not silently substitute content or devices.
