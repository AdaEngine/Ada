# Verification of SwiftLint compiler context

- **Date** 2026-12-11
- **Result**: verified

The runner regression reproduced a scoped declaration check that lacked its unchanged caller. The corrected adapter ran both configured analysis phases. A real two-file SwiftPM and SwiftLint run kept the declaration referenced across files and reported the neighboring unused declaration. Tests also cover missing compilation evidence, identical basenames, and both macOS spellings of a temporary directory path.

The real file-local analysis used the Swift 6.3.2 SourceKit and reported zero violations in 16 original changed sources. Independent source review traced 16 of the 18 previous declaration notices to compiled callers. The other two declarations were removed or inlined. The rebuilt engine passed 3,659 tests and the refreshed web contract passed all 305 WebUI tests.

The full declaration scan was interrupted while collecting the engine context. The publication gate requires a separate complete validation result.

A focused real SwiftLint declaration run on the 16 original changed sources and 11 confirmed caller files reported zero findings in the changed sources.
