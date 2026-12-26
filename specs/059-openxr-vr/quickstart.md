# Validation guide

Prepare the SDK, Swift platforms and SAGA override from the guide. Run python -m unittest discover -s Tools/Android/tests and swift test --filter OpenXR. Build the Windows room with swift build --product OpenXRRoom. Package the same room through Tools/Android/android.py build with each headset profile. Check the signed archive, launch offline on Quest 3 and repeat on Windows with SteamVR connected and the APK removed. Record cold starts, per-eye images, menu returns, controller recovery and the two-minute timing run from spec.md SC-001–006. Repeat in ordinary apps without the XR loader.

## Development preview evidence

The two source roots are based on AdaEngine af75029 and SAGA 0ec1175. Both include local changes. Keep the SAGA override until the external Vulkan API is published. The loader release is Khronos 1.1.65.

| Area | Observed result |
| --- | --- |
| Windows x64 | Swift 6.3.1 debug build succeeded. The packaged loader returned -51 with a missing runtime and SteamVR returned -35 with no headset. Both launches printed the corresponding recovery action and exited with code 1. |
| Windows Vulkan with simulated OpenXR | An isolated copy of the packaged executable ran a ten-frame sequence per format at 384 × 384 per eye. The test double supplied poses, actions, focus and Vulkan images. The game used the real device and SAGA. Each run submitted nine stereo pairs, skipped frame 6 and requested feedback only for the two fresh grips on frames 2 and 9. Left and right images differed on every submitted frame. All 18 eye images matched across sRGB RGBA8 and BGRA8 after comparing corresponding channels. The held cube moved before focus loss and its image stayed stable across the pause. This does not measure optical alignment, hardware vibration or refresh rate. |
| Android ARM64 | Swift 6.4 in WSL built both packages. apksigner and zipalign -P 16 passed. Confirmed distinct application IDs, launcher profiles, loader, license and NativeActivity exports. |
| Unit checks | 26 Android packaging tests, 5 SAGA Vulkan extension and queue tests, and 6 focused Swift Testing tests passed. The native frame harness passed invalid tracking, skipped rendering, recenter timing, partial acquisition, failed wait, paired release and diagnostics checks. |
| Documentation | DocC converted the AdaEngine catalog in WSL using a Windows symbol graph. The Windows DocC plugin build failed. Guide inventory and 69 offline entries verified. |
| Ordinary Windows rendering | The full Vulkan validation on the installed Swift 6.3.1 toolchain and GeForce RTX 4070 reported two issues in 518 tests. In a separate repeat, thinSlatsKeepStableLight passed. storiesHoldWithTemporalUpscaling still measured sky.opens = 0.88450944 against 0.9, also recorded in the earlier studio-playtest-gpu log. No thresholds were changed. Swift 6.3.2 was unavailable. |
| Limits | The full SwiftPM test run was unsuccessful. Focused Swift Testing used the SwiftPM product objects and a separate test runner. The quick contribution content check passed. The release review gate remains open. |

## Hand tracking preview

The hand tracking build supersedes the earlier controller-only packages. Both ARM64 APKs passed signature and 16 KiB alignment checks and retained their respective development certificates and application IDs. The Quest manifest requests optional hand tracking. The PICO manifest uses its own hand tracking metadata. The Windows debug build and archive verification passed.

The focused Swift Testing run passed 12 tests. All 26 Android tests and the native OpenXR harness passed. The updated guide converted with DocC in WSL. Guide navigation and offline catalog checks passed.

On Windows the isolated simulated runtime created and destroyed two hand trackers. In each ten-frame run the left hand lifted the cyan cube with a pinch. Focus loss hid the joint markers. After controller motion and a fresh grip, only frame 9 produced a haptic request. Nine stereo pairs matched between RGBA8 and BGRA8 after channel conversion. A separate run without the hand tracking extension used controllers and produced haptic requests on frames 2 and 9. These runs cannot establish tracking quality on a headset.

## Remaining device runs

On Quest 3 install the Quest APK with `adb install -r OpenXRRoom-quest-hands.apk`. For PICO 4 use `adb install -r OpenXRRoom-pico-hands.apk`. Disable PC streaming before testing standalone. For PC testing extract the entire Windows archive and start `Play.cmd` with SteamVR connected. The Windows archive requires the Swift 6.3.1 x64 runtime. Test fresh launches, pauses, controller reconnects, recentering, activity replacement, hand motion, throws and haptic feedback. Repeat SC-007–009 with hand tracking enabled and disabled. Keep the two modes separate in the run log.

| Device | Mode | Result |
| --- | --- | --- |
| Quest 3 | Standalone | Unverified, no ADB device attached |
| Quest 3 | Windows / SteamVR | Unverified, no headset reported by SteamVR |
| PICO 4 | Standalone | Unverified, no ADB device attached |
| PICO 4 | Windows / SteamVR | Unverified, no headset reported by SteamVR |

Record OS, runtime, interaction profile, image size, refresh rate, GPU, cold starts, menu cycles, missed display intervals and per-eye evidence. Exclude personal identifiers and motion histories. Measure SC-003 in release builds. The debug packages cannot establish the performance target.
