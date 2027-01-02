# OpenXR tasks

## Shared foundations
- [x] T001 [P] [US1] Test the normal and immersive manifests and integrity checks in Tools/Android/tests/test_android.py, then implement both profiles in Tools/Android/android.py and verified loader staging in Tools/OpenXR/sdk.py.
- [x] T002 [P] [US2] Test scoped Vulkan selection and implement creation, queue access and external color copies in SAGA/Sources/SAGAVulkan and Tests/SAGAFoundationTests.
- [x] T003 [P] [US1] Bind Khronos loader, negotiation, session lifecycle, spaces and color images in Sources/COpenXR with opt-in targets in Package.swift. Test missing runtime and invalid states.
- [x] T004 [P] [US3] Test action edges, tracked sides, velocity cancellation and asymmetric projection in Tests/AdaOpenXRTests and implement in Sources/AdaOpenXR and Sources/COpenXR.

## Shared rendering and hosts
- [ ] T005 [US2] Connect T002–004 in Sources/AdaRender and Sources/AdaOpenXR. Exercise submission ordering, two eyes, one simulation and clean failure.
- [x] T006 [US2] Integrate Windows message pump in Sources/AdaPlatform and stage verified x64 loader. Test packaged launch and diagnostics.
- [ ] T007 [US1] Integrate T001 and T005 in Sources/CAndroid and Sources/AdaPlatform/Android. Test recreation and deploy each signed ARM64 package.
- [ ] T008 [US3] Exercise shared interaction, throw, feedback and reset in the OpenXRRoom example on both hosts.

## Delivery
- [x] T009 Publish and check Sources/AdaEngine/AdaEngine.docc/Articles/Guides/OpenXRVR.md, AndroidApps.md and AdaEngine.md. Build DocC, verify navigation, example and applicable offline guides.
- [ ] T010 Verify published SAGA revision and pin in Package.swift. Run swift test, strict SAGA tests, GPU suite, dependency and diagnostics audit, non-VR controls and quickstart SC-001–006 with real hardware.
- [ ] T011 Converge tasks.md, run Ada contribution validation, independent review, fixes and done.

Use runner Red → Green → Refactor cycles per testable slice. T001–004 can run independently. T005 precedes T006–008. All evidence precedes T011.
## Optional hand tracking
- [x] T012 [US4] Test optional Quest hand permission, profile isolation and ordinary manifests in Tools/Android/tests/test_android.py. Implement in Tools/Android/android.py.
- [x] T013 [US4] Test missing capabilities and hand lifetimes with Tools/OpenXR/tests/frames.c. Add optional trackers, data source selection and validated joints to Sources/COpenXR.
- [x] T014 [US4] Test and implement poses, gesture hysteresis, hand/controller arbitration, arming and bounded release motion in Tests/AdaOpenXRTests and Sources/AdaOpenXR.
- [x] T015 [US4] Show hand joints, pointing, reset and grabs in Sources/OpenXRRoom. Exercise with synthetic poses and verify unavailable hands leave controller play intact.
- [ ] T016 [US4] Check updated guide and native builds. Verify profile-specific signed APKs and record SC-007–009 device evidence separately.
