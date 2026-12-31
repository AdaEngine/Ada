# Mobile Community experience

Honor the approved v1 proposal and keep the seven previously ported source files, mobile chat work and startup fix as the baseline. Limit implementation to the shared editor. Preserve the engine's existing platform boundary and script isolation.

1. Drive the first-run and filtered displays through AdaUI in MobileEditorHomeScreens and EditorCommunityView. Reuse shared actions, theme, material glyphs and local graphic resources. Test empty, error, clear and populated transitions.
2. Report byte counts from the bounded Community HTTP delegate to the package store, using the validated manifest and verified cache to determine missing payloads. Scope reporting and cancellation to one player load. Use real transport tests and a throttled local catalog to check partial, cached, cancelled and failed attempts.
3. Keep the current cover and scene identity. Integrate the sheet, back handling, pause, input and per-game sound with existing Studio APIs. Test navigation, state reset and input suppression in the real player and confirm both supplied games remain playable. Preserve preview and multiplayer behavior.
4. Update StudioMobileWorkspace.md and StudioAndroidMobile.md under Sources/AdaEngine/AdaEngine.docc/Articles/Studio, and the AdaEngine.md topic navigation. Walk through creating, playing, cancelling and replaying, then run guide and offline checks.
5. Collect before and after evidence in the Android 15 emulator, in Russian and English. Include the two game finishes, lifecycle, cold and cached launch. Check Swift Testing suites, coverage and lint, runtime smoke, required platform matrix and independent review. Report inaccessible platforms.
