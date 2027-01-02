# Implementation Plan: OpenXR VR

## Summary
Use one scene with independent Android and Windows entry points. Build on SAGA Vulkan and the existing spatial interaction model. See [decisions](research.md).

## Technical Context
Swift 6.2 language, Windows Swift 6.3.1, Android Swift 6.4 and native ARM64, Khronos C loader, Python packaging. Isolated AdaEngine and SAGA worktrees on codex/openxr-vr starting at af75029 and 0ec1175. Use ADAENGINE_SAGA_PACKAGE_PATH until a published revision can be pinned.

## Constitution Check
The reviewed specification has recorded approval. Restrict changes to the optional XR host, required integration points, example, tests and guide. Check each testable slice with Red, Green and Refactor evidence. Missing hardware prevents completion. No editor UI.

## Project Structure
- Tools/Android and Tools/OpenXR package only opted-in loaders and metadata (FR-001–002).
- SAGA/Sources/SAGAVulkan negotiates device and queue. Sources/COpenXR binds runtime events, images and actions. Sources/AdaRender bridges device and presentation (FR-003, FR-006–007).
- Sources/AdaOpenXR owns the frame loop and tracking. AdaPlatform and CAndroid own lifecycle. Reuse AdaSpatial and run the same example on both hosts (FR-004–009).
- Publish Articles/Guides/OpenXRVR.md and link from AdaEngine.md and AndroidApps.md under Sources/AdaEngine/AdaEngine.docc.

## Complexity Tracking
The Vulkan creation contract needs a separate SAGA revision. Keep both worktrees isolated and retain the existing default selection. No global OpenXR dependency.

## AdaEngine Validation
Run packaging unittests, SAGA strict concurrency tests, Swift Testing for spatial and lifecycle behavior, script/validate_gpu.sh, non-XR controls and packaged room checks per [quickstart](quickstart.md). Audit diagnostics and dependencies. Run DocC and scripts/check-docc-guides.py, offline checks if applicable, then converge, contribution review, separate review and done. Require SC-001 through SC-005 on Quest 3, record SC-006 separately.
- T012 through T016 implement US4 and FR-010–013. COpenXR negotiates optional hand tracking, uses side-specific trackers and exposes validated joints at the predicted display time. Use XR_EXT_hand_tracking_data_source when available to reject controller simulations. AdaOpenXR provides gesture classification, neutral arming, per-side selection and bounded throw samples. OpenXRRoom draws reusable markers and supports hands-only reset. Tools/Android adds Quest permissions and PICO profile metadata. Keep installed package identities.
- Verify SC-007–009 with native callback tests, deterministic Swift poses and input transitions, Android manifest tests, Vulkan simulated frames and separately recorded physical headset runs. Recheck user documentation, APK signatures and 16 KB alignment.
