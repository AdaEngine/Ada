# Studio Android OpenXR verification

## Reproduce the exports

Use a standalone desktop build with a matching BuildSDK as described in [Studio Android](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioAndroid.md). Stage the checked OpenXR AAR, compiler and SAGA sources together. Use a separate empty test directory for each profile. The integration test writes project files, debug signing credentials and exports there. Keep the credentials local.

Run the Swift Testing suite `EditorAndroidExportTests` first. For the real exporter, set `ADA_STUDIO_XR_EXPORT` to an absolute test directory and filter for `exportImmersiveGames`. The default profile is Quest with hand input and vibration. In a separate directory, set `ADA_STUDIO_XR_PROFILE=pico` for the controller-only case. The test reopens each project's settings, invokes Studio's exporter and locates the signed APK. Set `ADA_STUDIO_XR_SCRIPT_ONLY=1` to iterate on the animated scene alone.

Check each APK with Android build tools `apksigner verify`, `zipalign -c -P 16 4` and `aapt2 dump xmltree <apk> --file AndroidManifest.xml`. Expect ARM64 game and OpenXR loader libraries. Check that the AdaScript package contains Room.ascn. Quest should declare quest3 and quest3s and request hand tracking. Controller-only PICO should declare pvr.app.type with value vr and omit hand requests.

## Windows evidence

- Built the standalone editor and staged it alongside its SDK on Windows. The packaging smoke check passed. The compiler source was Sources/gravity-lang. Compiler diagnostics included malformed JSON messages during Windows builds, with successful exit and link.
- The focused Swift Testing run used the compiler and linker arguments from the editor's SwiftPM build. Fourteen active tests passed. Two opt-in integration tests were skipped in that run. Export without a device ran separately. The live device test remains blocked.
- The Windows Studio exporter with the WSL Android worker produced signed, aligned Quest and PICO packages for both AdaScript and Swift. Verified all four manifests, ARM64 game libraries and OpenXR loaders. Decoded the packaged Room.ascn and confirmed camera Z was -2 for both AdaScript builds. The Quest pair enabled hands and vibration. The PICO pair disabled them.
- Verified save, target switch and reopen for each build system, options isolated by project, menu choices, actual toggle taps, explicit serial selection, unavailable devices and cleanup with an unknown or mismatched process.
- Windows Vulkan snapshots covered English and Russian, narrow and normal settings, enabled Quest, disabled VR, controller-only PICO, selected device and unavailable device. The device menu used fixture data. The follow-up UI check covered a second active platform, multiple headsets and a long authorization warning. The OpenXR page uses Studio settings rows, with one page title and no extra divider. The menu highlights both selected rows, separates platforms from devices and aligns action labels with platforms. Tests reproduced the original 32-point rows and centered install action and verified the corrected 44-point rows, label alignment, refresh bounds and independent device and install actions. After adding the refresh bounds check and selecting the first available platform for portability, the final tests were replayed against saved pre-fix control sources in a separate test module and then against the rebuilt editor. The profile test inspected menu items and selected PICO through the presentation callback.
- Python Android and Windows worker suites, C hand-input checks, guide inventory, offline sync and DocC conversion passed. Independent review identified launch cleanup, menu contrast and example scene issues. The fixes were reviewed again.

## Outstanding acceptance

Use two devices to check that only the chosen destination receives the APK and installation leaves it closed. On each headset verify a moving cube in the AdaScript project and a grabbable cyan cube in the Swift project. Check stereo, pause and resume, stop, tracking loss, hand and controller switching, disabled grabs and vibration. The Room sample adds gesture reset and throws. Record results per headset and runtime.

No headset was listed by ADB. macOS, live keyboard and pointer states, alternate scaling, physical input and runtime startup remain unverified. The full contribution review and release gate remain open.
