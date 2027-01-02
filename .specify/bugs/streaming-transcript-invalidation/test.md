# Keep streamed replies local to their row verification

- **Slug** — streaming-transcript-invalidation
- **Tested** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

Edit the fortieth formatted response. The test originally observed 625 node rebuilds and requires fewer than 100 while the history row and list remain unobserved. The existing workflow test checks that a new goal supersedes a pending one and leaves completed goals alone.

## Checks performed

Windows x86_64, Swift 6.3.1, debug build. Run the package tests serially with the following filter.

~~~sh
swift test --package-path Editor --no-parallel --filter 'EditorAgentTranscriptTests|EditorAgentWorkflowBehaviorTests'
~~~

Both focused runs passed the original isolation budget and the goal checks. The combined transcript, workflow and SwiftPM tooling run selected 77 tests in 4 suites on Windows. Of those, 75 passed, two UI snapshot tests were skipped and none failed.
