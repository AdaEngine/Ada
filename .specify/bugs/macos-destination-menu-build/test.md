# Destination menu build verification

- **Result**: verified

The baseline macOS arm64 Release archive of `AdaEditor-Standalone` failed with `invalid redeclaration of 'chrome'` in `EditorAppleDestinationMenu.swift`.

After removing the duplicate, the same Release archive invocation on Xcode 26.6 compiled and linked the AdaEditor executable. The destination model tests remain part of the contributor run and are selected for this path in hosted CI.

The Xcode archive also completed, and the bundled launcher validated a temporary copy of MeshTerrainWorkshop. The first contributor package build failed while compiling the obsolete process references in `WindowPlayChannelTests`. The follow-up test rename leaves the archived production sources intact.

The follow-up passed 15 selected Editor tests covering the launch menu, Window Play, native AdaScript export, audio preview, the catalog and project settings. The native export test ran with SDKROOT unset. A separate miniaudio check measured a stopped-signal peak of 0.5 with group pitch processing and zero when disabled. In the engine suite, Audio PCM playback passed including the mixer-cycle case that had aborted in macOS CI.
