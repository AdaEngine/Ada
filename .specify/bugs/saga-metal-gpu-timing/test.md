# Verification of GPU timing on SAGA Metal

- **Date** 2026-12-11
- **Result**: verified

The existing `DynamicGlobalIllumination/gpuTime` test initially failed because it received no timing sample. An instrumented run on Apple M3 Pro showed that the device advertised timestamp queries and returned zero for an end-only sample in the sky-visibility command buffer. The paired Metal capture returned both boundaries. The same test passed again on the final build and confirmed that enabling measurement preserves the expected lighting.

The final macOS GPU run using `DynamicGlobalIllumination|SAGACommandCompletionTests|SAGAMetalNativeSubmissionTests` passed all 26 tests in four suites. The exact Red/Green test commands are recorded by the contributor runner. SwiftLint for both timing sources, quick contributor checks, and `git diff --check` passed. Vulkan retains its existing timestamp layout. No Vulkan or physical iOS run was performed for this change.
