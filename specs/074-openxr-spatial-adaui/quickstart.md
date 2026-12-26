# OpenXR spatial panel checks

Use the [OpenXR guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Guides/OpenXRVR.md) to build the room. Keep AdaEngine and SAGA in sibling checkouts. The local OpenXR changes to SAGA are required in addition to its 8a3ebd6 base. The ordinary remote pin does not supply the external Vulkan provider.

## Reproduce

1. Start OpenXRRoom. Move the cyan cube with the left controller. Release the squeeze. Point at Reset cubes and press the trigger. Keep holding. Release over the label and confirm the cube returns once.
2. Repeat but move away while holding. Release outside. Expect no reset. Try a nearby thumb and index pinch, a lost index sample, a menu interruption, and a fresh gesture after recovery. Keep the opposite hand on a different cube.
3. In a Studio 3D project add a World Space UI Component in front of the active camera. Bind a source view and an action. Export for Android OpenXR. Check the same binding and a visible change in each eye. Put opaque geometry between the viewer and the panel. Confirm neither trigger nor pinch invokes a hidden button.

## Local evidence on Windows

- Based on AdaEngine main 1ff20a88e. The 315 fast-forward touched Playground and the shared offline guide. The offline catalog was regenerated. The main worktree was not used for implementation.
- Swift 6.3.1 debug OpenXRRoom linked. A focused Swift Testing executable linked against the product objects passed 16 tests. Trigger without squeeze originally produced no ray. The occlusion regression originally clicked twice instead of once. Both tests passed on repeated runs after correction. The second Red log tests occlusion despite the reused trigger description in the local runner.
- A simulated OpenXR runtime drove Vulkan on Windows. The ten-frame sequence submitted nine stereo pairs, with zero layers on the skipped frame. The cube regions matched between controller release and pinch in each eye. Release outside matched loss of tracking and did not reset the cube. A simulator cannot establish real hand reach, depth comfort, headset timing or performance.
- Android under WSL built both ARM64 development APKs. Checked signing and 16 KiB alignment, distinct package IDs, headset metadata, native game library and OpenXR loader. The Android tools passed 27 tests. The native frame harness passed. Windows build worker ran one test with three skipped.
- Windows Studio compiled. After the initial link failed to locate Lore, replaying the SwiftPM link with the installed Lore SDK succeeded. The focused Studio Android run reported 16 tests with two gated device/export tests skipped. Both generated AdaScript player variants parsed. Windows Vulkan snapshots covered English and Russian, narrow and normal settings, enabled and disabled controls, headset choices and simulated device lists. No live macOS run, headset, pointer hover or keyboard traversal evidence.
- DocC conversion with an existing AdaEngine symbol graph produced the OpenXR article in WSL. Guide classification and 72 offline guides passed.
- Separate review found missing XR source staging and UI registration, direct interaction behind opaque geometry and missing macOS menu commands. The changes were re-reviewed after correction. Final signoff remains blocked by incomplete platform and validation evidence. The quick profile flagged SDK checksums, Python analyzer findings and Swift style issues. No rule was disabled. The full SwiftPM and serialized GPU suites were not certified on this revision.
