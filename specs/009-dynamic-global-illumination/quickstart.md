# Validation scenarios

Prerequisites: the engine's pinned Swift toolchain, a Vulkan or Metal GPU, repository root as the
working directory. Reuse one scratch directory if the shared `.build` belongs to another toolchain.

| Scenario | Command | Expected |
| --- | --- | --- |
| Volume proof | `swift test --filter SAGAVolumeTextureTests` | Compute-written volume reads back per voxel |
| Settings and old scenes | `swift test --filter GlobalIllumination3DSettingsTests` | Missing keys decode to project default, which resolves to off |
| Mesh fields | `swift test --filter MeshDistanceFieldTests` | Error within one voxel diagonal; damaged files rejected |
| Scene field | `swift test --filter SceneDistanceField3DTests` | Scrolling and edits dirty only affected bricks |
| Studio round trip | `swift test --package-path Editor --filter EditorGlobalIlluminationSceneTests` | The method survives load and save |
| GPU pixels | `script/validate_gpu.sh` | Existing references unchanged; room scenarios pass |
| Example | Build and run the complete example of the article as an executable target | Room is lit through its skylight; status prints `dynamic` |

Room scenarios (SC-001): closed room receives at most 5% of open sky light; removing a wall settles in
30 frames; camera travel keeps frames under twice the median; off path matches existing pixels.

Performance (SC-003, SC-004): release benchmark as described in `AGENTS.md`, quiet machine, RTX 4070,
1920x1080, moving camera and objects; record median `globalIllumination` time and reported memory.

## Recorded evidence

Baseline (Windows, RTX 4070, Swift 6.3.1, commit 88f2b8f9, 2026-12-05): `script/validate_gpu.sh` passed,
441 tests in 83 suites, about 36 minutes with other builds running on the machine.

Performance (Windows, RTX 4070, Swift 6.3.1, release, 1920x1080, 2026-12-06), benchmark case
`dynamicGlobalIlluminationBudgets`: 400 spheres, 16 moving boxes, moving camera, 180 measured frames.

| Run | Off, median GPU ms | Dynamic, median GPU ms | Added ms | `globalIllumination` ms | Longest / median frame |
| --- | ---: | ---: | ---: | ---: | ---: |
| Manual fetches (rejected) | 1.649 | 4.157 | 2.508 | 2.413 | 1.30 |
| Filtered sampling 1 | 1.658 | 3.515 | 1.857 | 1.615 | 1.37 |
| Filtered sampling 2 | 1.656 | 3.208 | 1.552 | 1.454 | 1.29 |
| Filtered sampling 3 | 1.654 | 3.550 | 1.896 | 1.631 | 1.52 |

- SC-003 (at most 2.0 ms added): met in all three runs with filtered sampling, with 0.1 to 0.45 ms margin.
- SC-004 (at most 128 MiB per view): met, 53,256,716 bytes (50.8 MiB).
- US1 scenario 3 (camera travel frames at most twice the median): **only partly evidenced**. The benchmark camera
  oscillates 6 m inside the 12.8 m window of level 0 (longest / median frame 1.29 to 1.52), and the room
  `cameraTravel` test covers 60 m of travel but asserts only that at most 512 bricks are written per frame. A
  frame time measurement of travel beyond the covered range is not recorded (independent review, finding 3).
- For reference, with zero trace steps the method added 0.34 ms: the depth prepass, filter and composition.

Validation (Windows, 2026-12-06):

- `script/validate_gpu.sh`: 456 tests in 84 suites passed (baseline 441 in 83). Two source edits came after
  that run, each followed by the 14 room tests only: a strict memory safety warning fix in the mesh data upload
  and a reformat of the `sky.encode` call in `Main3DRenderNode.swift`. The full suite and the benchmark are
  repeated on the final tree before closing (see the last entry of this section).
- Final tree after the independent review (2026-12-06): `script/validate_gpu.sh` 456 tests in 84 suites passed,
  including the two source edits listed above. Benchmark: off 1.648 ms, dynamic 3.213 ms, so 1.565 ms added
  (1.468 ms in `globalIllumination`), longest / median frame 1.23, memory 53,256,716 bytes. Review changes
  since then are tests and documentation only (resource release assertions in `offPath`, article limits).
- Studio agent contract: it was already stale at the base commit; regenerated from a current Ada Studio
  build, `--check` passes. Offline documentation `--check` passes.
- DocC: **blocked on Windows**. The AdaEngine catalog build stops while writing output ("The file name is
  invalid"), and `docc convert` of a single article also fails on its final move. The article itself
  reports no warnings. Generate on macOS or in CI.
- macOS (Metal) and Linux (Vulkan): **blocked**, no hardware in this environment.

Full review profile (`run --stage review`, Windows, 2026-12-06). It does not pass:

| Check | Result | Cause |
| --- | --- | --- |
| git-diff, content, Python lint, analysis and tests, offline docs | Passed | |
| swift-build, swift-analysis, editor-build | Passed | |
| swift-tests | 1 of 3500 failed | `AdaScriptNativeImportTests`: clang does not find its temporary source. AdaScript is not changed here; skipped in headless mode, where 3477 tests passed. |
| editor-tests | Failed, suite incomplete | Six UI and agent tests fail, and they fail the same way with this task's Studio files reverted. Animation tests such as `nativeCurveFieldsCommitOneUndo...` stop the process with a stack overflow while AdaUI builds nested `TextField` views. Neither was run on a checkout of the base commit. |
| gpu, runtime-smoke | Failed | The runner's default GPU scratch directory holds broken package checkouts. The direct run above passed; it takes longer than the runner's 900 second limit. |
| web-analysis-build, web-tests, web-localization | Failed | `Editor/WebUI` has no `node_modules`; nothing was downloaded. Only `agent-contract.json` changed there. |
| editor-analysis | Blocked | SwiftLint reported no analyzed files. |
| secrets | Failed | One heuristic finding: the existing SAGA revision hash in `Package.swift`. |
| swift-lint | Blocked | 67 findings, all on lines that existed before this task, in files it changes. |
| platform-matrix | Blocked | No macOS or Linux hardware. |
| dependency-review | Blocked | No command supplied. `Package.swift` adds one internal target dependency, `AdaAssets`. |
