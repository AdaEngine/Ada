# Await the Web output callback before asserting the destination verification

- **Slug** — web-run-output-order
- **Tested** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

Run the toolbar Web destination test as part of the full editor suite. It received a nil URL twice in full Windows runs. All 25 isolated attempts and three runs of its suite passed before the change, so the intermittent pre-fix failure was documented separately from deterministic Red evidence.

## Checks performed

Windows x86_64, Swift 6.3.1, debug build. Run the package tests serially with the following filter.

~~~sh
swift test --package-path Editor --no-parallel --filter 'SwiftToolingTests'
~~~

The combined transcript, workflow and SwiftPM tooling run selected 77 tests in 4 suites on Windows. Of those, 75 passed, two UI snapshot tests were skipped and none failed.
