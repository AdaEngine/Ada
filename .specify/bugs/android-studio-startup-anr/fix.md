# Bug Fix: Android Studio cold launch

- **Slug**: android-studio-startup-anr
- **Fixed**: 2026-12-30
- **Assessment**: ./assessment.md
- **Status**: applied

## Summary

The Android Studio navigation window now uses the 2D host renderer. Its
first document viewport starts shader preparation on a concurrent executor
and uses the existing resource progress view until preparation finishes.

## Changes

- WindowGroup forwards a Studio SPI configuration to DefaultAppWindow.
  The default transformation preserves all plugins for other hosts.
- AdaEditorPhoneApp excludes Core3DPlugin and Model3DPlugin in its Android
  shell. The scene viewport still registers both.
- The Android host shares one lazy preparation across MobileEditorSceneEditor,
  3D Play and Community. MobileAdaScriptProjectService awaits it inside the
  cancellable Play request. EditorCommunityPlayerView keeps the existing
  loading state until the cache is ready. 2D game launches bypass this work.
  Core3DPlugin populates the device module cache for expensive flat mesh,
  cloud and atmosphere shaders. World and pipeline setup remain on the main
  actor, including normal on-demand loading if the optimization fails.

## Tests and local verification

Tools/Android/tests/test_studio_startup.py uses a dedicated test package on
the emulator selected by ADA_STUDIO_TEST_SERIAL. The original build failed
at 4.36 s from native window to active frame and timed out on focus under load.
The first fix removed the launch timeout but could still stall the first
viewport. Starting compilation alongside the home screen also competed with
its first draw under contention. See test.md for the final device checks.

## Deviations from Assessment

None. The change leaves Android's input dispatch and timeout policy intact.
