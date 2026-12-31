# Mobile Community Play remains on the game card

- **Slug**: mobile-community-play
- **Created**: 2026-12-30
- **Source**: user report and local Android 15 reproduction
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Report
“Исправь запуск игр сообщества в мобильной студии, чтобы они открывались в том же окне. Потом пройди весь путь заново, поиграй в обе игры и сделай скриншоты.”

## Symptom and reproduction
1. Open Studio on an Android 15 x86_64 phone emulator and switch to Community.
2. Select Sky Sprout or Jump Bud in the local catalog. The public catalog was empty during the initial run.
3. Press Play. The card returns to idle after the package downloads. No interactive scene appears. Repeating from cache gives the same result.

The mobile contract in Editor/Documentation/AgentGuides/mobile-cloud.md calls for embedded AdaScript play. The failing run, including the two native errors, is preserved under .build-tools/community-play-qa-20261230/logs.

## Suspected code paths and root cause
High confidence. EditorCommunityDetailView.play calls EditorCommunityLinkRouter.open after the availability check. Its spawnWindow call conflicts with the one-window guard in Sources/AdaPlatform/Android/AndroidWindowManager.swift. Download integrity and the empty public catalog are separate from this failure.

## Proposed remediation
Use the existing mobile fullScreenCover and EditorCommunityPlayerView in the home window. Preserve the checked game, the client, the detail stack, browser handling and the separate preview entry point. Close and Android Back should dismiss only the active game. Use existing touch controls and the Studio theme.

## Files likely to change
- Editor/Sources/AdaEditor/UI/Community/EditorCommunityView.swift
- Editor/Sources/AdaEditor/UI/Community/MobileEditorHomeTabs.swift
- Editor/Sources/AdaEditor/UI/Community/EditorCommunityPlayerView.swift
- Editor/Sources/AdaEditor/UI/Mobile/MobileEditorRootView.swift
- Editor/Tests/AdaEditorTests/EditorCommunityUITests.swift

## Tests and risks
Exercise the native card and Close via AdaUI. Check real Android navigation, download, restart, touch play, dismissal and replay for both API versions. Prevent an underlying tab bar from swallowing game input. Keep release and integrity checks, cancellation, private assets and world teardown intact. No changes to cloud state or game rules.

## Current main

Port the reproducer and in-place fix to 57c6f0499 with the current mobile tabs, studio chat state and Android startup improvements. Check the declared Input resource in both scripting paths without permitting console access or native extensions.
