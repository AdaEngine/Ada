# Tasks: Liquid Glass render performance

## Setup

- [x] T001 Record the approved design revision and establish the separate worktree for `specs/074-liquid-glass-render-performance/spec.md`.

## User Story 1 - Work in Studio with Liquid Glass

- [x] T002 [US1] Establish the unchanged Windows Vulkan baseline and add matched GPU workloads to `Tests/AdaUITests/GlassMetalRenderingTests.swift`.
- [x] T003 [US1] Reduce equivalent fragment work in `Sources/AdaCorePipelines/Assets/Shaders/glass.wesl`.
- [ ] T004 [US1] Compare glass-heavy and no-glass timings, capture area and counts, and per-window Studio/Play presentation. Record the evidence under the task validation directory and link it from `specs/074-liquid-glass-render-performance/quickstart.md`.

## User Story 2 - Preserve authored glass in Play

- [x] T005 [US2] Verify rendered equivalence and capture stability in `Tests/AdaUITests/GlassMetalRenderingTests.swift`.
- [ ] T006 [US2] Integrate the focused test in `script/gpu_validation_package.py` and `script/validate_gpu.sh` and run the applicable AdaUI and serialized GPU suites.

## Convergence and review

- [ ] T007 Run Spec Kit convergence and contributor validation, resolve findings, and obtain independent review against `specs/074-liquid-glass-render-performance/spec.md`. Record any blocked checks.

## Convergence findings

- [ ] T008 Exercise the real Studio and Play draw path with intervening UI, scissor clipping, viewport offsets, camera scaling, and simultaneous resized windows. Extend the evidence from `Tests/AdaUITests/GlassMetalRenderingTests.swift` to cover the required behaviors and distinguish them from shader-only parity.
- [x] T009 Implement the bounded Windows Vulkan prefilter in `Sources/AdaUI/Render/GlassHorizontalPrefilter.swift` and test eligibility and fallback in `Tests/AdaUITests/GlassBackgroundCaptureTests.swift`.
- [x] T010 Compare both passes against the approved native baseline in `Tests/AdaUITests/GlassMetalRenderingTests.swift`, including matched pixel outputs and GPU timestamps that bracket every capture and filtering command.
