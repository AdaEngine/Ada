# Run the hosted scene binding checks verification

- **Slug** — missing-scene-runtime-check
- **Tested** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

Run the workflow recipe selector with a single scene binding edit, and again with all changed paths. Check the actual argument vector for each. The original selector omitted the required runtime command. Both now select the same nonempty Swift test filter. The complete change set also selects the platform and dependency checks.

## Checks performed

Windows x86_64, Swift 6.3.1, debug build. Run the package tests serially with the following filter.

~~~sh
swift test --no-parallel --filter 'ScriptHUDInvalidationTests|AdaTransformTests|AnimationLOD3DTests|Model3DIncrementalExtractionTests|Model3DRenderItemsExtractionTests'
~~~

The selected command ran twice against the SwiftPM debug test build. Both runs passed 31 tests in 6 suites, including the numeric HUD update and incremental mesh extraction cases.
