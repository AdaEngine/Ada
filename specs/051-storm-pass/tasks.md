# Storm Pass tasks

Paths below use the package Showcases/StormPass and its Sources/StormPass directory. All three stories have P1 priority.

## Setup and foundation
- [x] T001 Create Package.swift, pin dependencies in Package.resolved and configure an isolated native build.
- [x] T002 Record Red in Tests/StormPassTests/StormPassTests.swift for Shot.interval and Timeline.time boundaries from [model](data-model.md). Implement Timeline.swift and repeat Green and Refactor.

## Aerial reveal (US1)
- [x] T003 [P] [US1] Build Valley.swift with Valley.height, layered terrain, wet channels and visible rock groups. Test camera clearance in StormPassTests.swift.
- [x] T004 [P] [US1] Implement native indexed raster draws and cloud illumination in StormRender.swift and StormShader.swift. Inspect 8 s and moving ridgeline after integration.

## Crossing (US2)
- [x] T005 [P] [US2] Author articulated geometry in Rover.swift. Connect wheel contacts to Valley.height and test entry and exit.
- [x] T006 [US2] Add water, mist and wake in StormShader.swift. Verify at 24, 36 and 54 s and across the loop.

## Playback and measurement (US3)
- [x] T007 [P] [US3] Implement StormPass.swift for native playback, captures and errors. Test the [CLI](contracts/cli.md).
- [x] T008 [US3] Test Run.frames and Run.duration in StormPassTests.swift. Implement Benchmark.swift, measure both segments and full route, log GPU profile and check SC-003 to SC-005.

## Delivery
- [x] T009 Publish README.md at root and package, Sources/AdaEngine/AdaEngine.docc/Articles/3D/StormPass.md and AdaEngine.md topic. Check DocC and examples.
- [ ] T010 Run package tests, GPU validation, release benchmarks and platform checks, converge, refresh contribution evidence, obtain independent Ada review and verify Done.

T001 precedes T002. Then T003, T004, T005 and T007 can proceed in parallel on separate files. Join before T006 and T008. Finish with T009 then T010. Each shot can be inspected with a direct capture before integrated playback.

## Convergence

- [x] T011 [US2] Integrate the requested redistributable landscape scans and rover instruments in Scans.swift, Scans/, Valley.swift, StormRender.swift and StormShader.swift. Record their sources in the package README. Check bundle decoding in StormPassTests.swift and inspect the new stills.
- [x] T012 [US3] Separate the Sources/Player/Player.swift entry point from the scene module in Package.swift so Windows Swift Testing can discover the suite.
- [ ] T013 [US3] Verify the additional hardware targets and full symbol documentation build. Keep partial checks and design deviations visible in the review report.

## Verification notes

- T008 covers the two real-time intervals and the full minute on Windows Vulkan. Each presentation run uses the first 15 seconds and the remaining 45 seconds of a continuous take. Hardware parity remains open under T013.
- T009 covers the DocC article and its parent navigation built with the top-level AdaEngine symbols, the offline snapshot, command-line tests, direct frames and recorded playback. Full-symbol DocC fails on Windows with invalid filenames. Clean-checkout and cross-platform coverage remain open.
- The user selected separate reflection and mist passes over the earlier analytic treatment. The final implementation uses half and third dimensions, respectively, with reduced terrain meshes.
- The Release test suite includes a damaged mesh check and invalid presentation checks. Native direct 1080p captures at 8, 24, 36 and 54 seconds match the corresponding raw frames of the final 1,800-frame take byte for byte.

- [x] T014 [US2] Render indexed planar reflections in a half-size attachment and integrate mist above the reduced terrain into a third-size attachment in StormRender.swift, StormShader.swift, Weather.swift and Valley.swift. Test resolution rounding and check reflected lights at 36 seconds.
- [x] T015 [US3] Propagate scene failures, reject invalid window runs and derive spray from individual wheel contact. Update benchmark and resource tests.

## Contact revision

- [x] T016 Add framing, weather and hull coverage to StormPassTests.swift, implement the clock and final move in Timeline.swift.
- [x] T017 Build the vessel and rain field in Contact.swift. Integrate with StormRender.swift, StormShader.swift, Weather.swift and Valley.swift. Check the ford, rain and reveal.
- [x] T018 Update package README, DocC article and offline catalog. Repeat captures, timing and review with the same settings.

The original camera failed the contactFraming test at all four sampled times, including a projected rover height of 0.5926 instead of 0.64–0.78. After the camera move the 12 Release tests passed. The added coverage checks weather, lights preceding the hull, camera continuity at 30 Hz, replay reset and clear space inside the aperture. Native Vulkan inspection at 24, 46, 54 and 58 seconds informed revisions to the mud response, rain depth, mist at the skyline, ship placement and keel clearance.

Contact delivery evidence on RTX 4070, driver 610.88, Windows SAGA Vulkan immediate, Release executable SHA-256 AF0371D37A1ED0EE1B0FC52963107D07A61332F3BBB7E2152F9182E2F112F7D4.

| Native size | Aerial FPS | Chase FPS | Full FPS | Previous full FPS | Change |
| --- | ---: | ---: | ---: | ---: | ---: |
| 2560 × 1440 | 200.89 | 245.59 | 234.37 | 213.93 | +9.6% |
| 3840 × 2160 | 124.08 | 163.36 | 153.57 | 137.02 | +12.1% |

One warmup and three complete real-time passes per size. The cloud integration uses eight samples with adjusted optical depth and low gravel skips unused basalt reads. Presentation timing includes all weather effects and the separate reflection and fog passes. Local evidence in .build-tools/storm-pass includes Contact-FPS.md, contact-fps.log, contact-profile-aerial.log and contact-profile-chase.log. The 1,800-frame 1080p movie is a separate deterministic capture. Six independent stills at 8, 24, 36, 46, 54 and 58 seconds matched the raw take byte for byte (Contact-Check.txt). The updated guide is in the offline catalog and the top-level-symbol DocC build. T010 and T013 remain open.

## Aerial concept follow-up (US1, FR-002, FR-003, SC-001)

- [x] T019 Restore a visible grass-covered lip through 8 seconds, dense sheltered sedges beside the ford and more moss on ledges. Verify route clearance, plant coverage and the 15 second cut.
- [x] T020 Make the cloud opening, shafts over water and pockets of low cloud crossing the cliffs legible against aerial-concept.png. Preserve the squall and ship. Inspect the live film and repeat the two presentation tests. Refresh the scene author guide and offline catalog.

## Revision 3

- [x] T021 FR-011 Vary the rock steps, texture distribution and plant density in Valley.swift and StormShader.swift. Inspect the right wall and both banks.
- [x] T022 FR-012 Generate a flock in the local scene, animate wing joints and banking, check visibility at 4 and 8 seconds.
- [x] T023 FR-013 Add deterministic wheel clods and local surface deposits in Rover.swift, Timeline.swift and StormShader.swift. Check the ford rinse, rain, seek and reset with tests and captures.
- [x] T024 Update both guides, refresh the offline catalog, compare captures and repeat performance validation and review.

### Flight evidence

The first ridge check found 429.85 m of clearance at eight seconds, with 44,640 blade vertices on the banks. The first denser meadow check found 451,824 vertices and no emission seeds for the six wheel contacts. Both cycles have recorded Red, Green and Refactor results. Additional tests cover the deterministic flock and mud cycle. The latter caught incomplete wetting during the squall. The final Release suite passed all 18 tests after correcting the rain response and rounding interpolated wheel identifiers.

The flight keeps the grass and rocks in frame at eight seconds, follows the rover into the cut, and uses the existing mist target for low cloud. Direct 1080p captures at 4, 8, 16, 24, 29, 36, 46, 54 and 58 seconds matched all corresponding native frames of the continuous 1,800-frame recording byte for byte. The package README, DocC article and offline catalog include the new shot details. Top-level-symbol DocC navigation and the article were verified on Windows.

| Native size | Aerial FPS | Chase FPS | Full FPS | Contact full FPS | Change |
| --- | ---: | ---: | ---: | ---: | ---: |
| 2560 × 1440 | 187.31 | 238.90 | 225.97 | 234.37 | −3.58% |
| 3840 × 2160 | 113.47 | 157.74 | 146.67 | 153.57 | −4.49% |

RTX 4070, driver 610.88, immediate Vulkan, three full passes after warmup. The Release executable SHA-256 is 9D4C59027520445A6DD869C38759654FDB45450BB474E32F4328923321EF05C7. Local evidence lives in .build-tools/storm-pass/Final-FPS.md, Final-Check.txt, final-fps.log, flight-release.log and the two final-profile logs. T010 and T013 remain open.

## Floodplain detail

- [x] T025 [US1] Widen the braided floodplain and test connected wet spans while retaining the ford in Valley.swift and StormPassTests.swift.
- [x] T026 [US1] Refine mountain projection, boulder grounding and meadow density in StormShader.swift and Valley.swift.
- [x] T027 [US1] Inspect ridge and chase captures, compare native timings and update the Storm Pass guide and DocC article.

### Floodplain verification

The first of 19 Release tests to exercise the new bed found 28 wet spans across eight sections. They covered 8.88% of the sampled width. The final field has 50 spans covering 24.95%, with five to eight per section. The count excludes spans under ten metres and the open sea. All 19 tests passed after implementation and again after refinement. A first version left regularly spaced lines. Independent bends and widths break them up in the final shot.

The colour pass blends the two basalt projections after sampling, and terrain vertices store the contact shade of nearby static boulders. The existing passes and camera remain in use. No Solari integration. The README, DocC article and offline catalog cover the river changes. The Windows article and navigation build with the top-level symbol graph succeeded with unrelated tutorial warnings.

| Native size | Aerial FPS | Chase FPS | Full FPS | Flight full FPS | Change |
| --- | ---: | ---: | ---: | ---: | ---: |
| 2560 x 1440 | 174.77 | 223.55 | 211.36 | 225.97 | -6.47% |
| 3840 x 2160 | 107.16 | 150.33 | 139.54 | 146.67 | -4.86% |

RTX 4070, driver 610.88, immediate Vulkan, one warmup and three complete runs per size. The full medians are 2.57 FPS below and 2.52 FPS above the original SC-007 baselines respectively. Both shots exceed SC-004 on this GPU. Nine direct captures at 4, 8, 16, 24, 29, 36, 46, 54 and 58 seconds matched the corresponding unencoded frames of the full 1080p take. Inspect the ridge, verge, ford and ship with the five native 4K comparisons. Local evidence is in .build-tools/storm-pass/Braid-FPS.md, Braid-Check.txt, braid-fps.log, sections.log, braid-proof.png and StormPass-Compare.html. The previous engine GPU validation issue, full-symbol documentation, clean checkout and other hardware checks remain open under T010 and T013.
