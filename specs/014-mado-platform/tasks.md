# Tasks for the Mado platform migration

## Desktop foundation

- [x] T001 [US1] Add focused executable coverage for the platform/renderer selection path in `Tests/AdaPlatformTests/` and capture baseline evidence.
- [x] T002 [US1] Connect the pinned Mado development dependency only to applicable `AdaPlatform` configurations in `Package.swift` and lockfiles. Verify the manifest and add Linux prerequisite coverage in the existing tooling.
- [ ] T003 [US2] Implement the Mado event-loop bridge, window registry and serialized update driver in `Sources/AdaPlatform/Mado/`. Exercise wake, frame deadlines, multiple windows and shutdown through the production path.
- [ ] T004 [US1] Integrate the Windows Mado event loop and HWND lifecycle in `Sources/AdaPlatform/Windows/`. Cover native dialogs, extended client title bar, DPI, drop handling, raw input, focus and renderer retirement.
- [x] T005 [US1] Integrate Linux X11 and Wayland windowing and input in `Sources/AdaPlatform/Linux/` and the Wayland presentation bridge in `Sources/AdaRender/RenderSurface.swift` and `Sources/AdaRender/Backends/SAGA/`. Verify both backends and fallback selection.

## Hosted platforms

- [x] T006 [US3] Integrate Android activity surface/input ownership and preserve host services in `Sources/AdaPlatform/Android/`, `Sources/CAndroid/` and relevant Android package sources. Verify real APK input and surface replacement.
- [ ] T007 [US3] Integrate the reusable Mado browser host, canvas and events in `Sources/AdaPlatform/Web/` and `Plugins/AdaWebExportPlugin/`. Verify existing Web Player and Studio browser bundles.
- [ ] T008 [US1] Validate required differences in the separate Mado worktree and pin the resolvable delivery revision. Record downstream builds for Apple and headless configurations.

## Delivery

- [x] T009 Document and verify a standalone drawing example and reference it from `Sources/AdaEngine/AdaEngine.docc/Articles/Developers/WindowingAndInput.md` and `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`.
- [ ] T010 Complete the runtime scenarios in `quickstart.md`, run the Ada validation profile and convergence analysis, and obtain an independent review of the final code and evidence.
