# Release stale moving shadow passes verification

- **Slug** — retained-moving-shadows
- **Tested** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

Warm four cached cascades with static geometry and a skinned caster. Check that the moving lists contain draws, remove that caster and render one frame. Each of the four moving passes must have no draw items and zero visible meshes immediately after that frame.

## Checks performed

Windows x86_64, Swift 6.3.1, debug build. Enable the Vulkan test backend with ADAENGINE_GOLDEN_SAGA=1 and ADAENGINE_SAGA_WINDOWLESS=1. Run the package tests serially with the following filter.

~~~sh
swift test --no-parallel --filter 'removingLastMovingCasterDiscardsCachedDraws'
~~~

Before the fix, the native test found stale moving draws after removal. It passed twice on the same Vulkan device after the fix.
