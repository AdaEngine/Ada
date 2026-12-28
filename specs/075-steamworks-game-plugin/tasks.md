# Steamworks game plugin tasks

## Preparation

- [x] T001 Record the approved design, package boundaries, platform prerequisites and validation dependencies.

## Install and configure

- [x] T002 [P] Exercise ZIP installation, update and removal with real temporary project files in `Editor/Tests/AdaEditorTests/EditorSteamworksAddonTests.swift`. Verify receipt and machine-local preference isolation.
- [x] T003 [P] Implement the fixed addon receipt and install routing in `Editor/Sources/AdaEditor/StudioTools/EditorSteamworksAddon.swift` and `EditorStudioPluginInstaller.swift`. Wire the existing tool host and settings row.
- [x] T004 [P] Add opt-in and App ID to `Editor/Sources/AdaEditor/ProjectRuntimeConfiguration.swift` and the existing Runtime settings draft, model and view. Localize and persist SDK selection in machine preferences.

## Steamworks in gameplay

- [x] T005 [P] Use Swift Testing for request, confirmation, timeout and inactive host cases in `Tests/AdaScriptingTests/AdaScriptSteamworksTests.swift`.
- [x] T006 [P] Implement the serialized lifecycle and Windows ABI bridge in `Sources/AdaScripting`. Bind the stable API through the annotated AdaScript VM, compiler catalog, and supported fallback in existing exports.
- [x] T007 [P] Start and stop the optional integration with the Windows game process in `Editor/Sources/AdaEditor/Player/WindowPlaySession.swift` and `WindowPlayApp.swift`. Keep the developer App ID data in the owned child directory.

## Standalone release

- [x] T008 [P] Test Windows packaging and rollback in `Editor/Tests/AdaEditorTests/EditorWindowsGameExportTests.swift`.
- [x] T009 [P] Implement the standalone Windows game role and export staging in `Editor/Sources/AdaEditor/Player/EditorWindowsGameExport.swift` and the editor's existing native export command path.
- [x] T010 [P] Produce the deterministic Store ZIP and its required catalog metadata and preview using files under `Tools/Steamworks`. Keep the ZIP payload declarative.

## Documentation and release checks

- [x] T011 [P] Add `StudioSteamworks.md`, the navigational entries and generated offline guide. Validate the example and documentation using the production paths.
- [ ] T012 Run focused and complete contribution validation. Verify Studio Window Play and a Steam-launched export with the required test app and account.
- [ ] T013 Run convergence and independent review, resolve findings, and verify Done evidence.
- [ ] T014 Publish the Tools listing using an authorized Ada Store account and verify the downloadable ZIP and version.
