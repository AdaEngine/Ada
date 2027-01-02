# OpenXR spatial panel tasks

- [x] T001 [US1] Test controller rays, release and interruption in Tests/AdaOpenXRTests/OpenXRTests.swift. Record Red, Green and Refactor.
- [x] T002 [US2] Exercise independent hands, loss, rearming, release outside, obstruction and simultaneous grabs. Map gestures and filter consumed grips in Sources/AdaOpenXR/OpenXRInput.swift and OpenXRHands.swift.
- [ ] T003 [US3] Wire Sources/AdaOpenXR/OpenXRHost.swift and Sources/AdaEngine/Scenes/SpatialSession.swift to one retained session including authored sources, cleanup and stereo camera draws. Verify update counts and bindings.
- [x] T004 [US1] Add a working Reset attachment to Sources/OpenXRRoom/OpenXRRoom.swift and check controller and pinch operation.
- [x] T005 [US3] Update OpenXRVR.md, check AdaEngine.md, StudioAndroid.md and offline navigation. Build DocC and the example.
- [ ] T006 Run focused and full checks, native harness, serialized GPU tests and Windows and Android builds. Record actual headset results separately. Converge, validate for review, obtain independent Ada review and verify done.

See [validation notes](quickstart.md). The host and exporter are implemented. T003 still needs a bound scene running on a headset. T006 requires platform verification and the complete contribution gate.
