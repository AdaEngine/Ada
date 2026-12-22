# Bug assessment — Studio runtime and AdaScript draft checks

- **Source**: Ada #259 Studio test run on the synchronized main baseline
- **Verdict**: valid
- **Result**: in-contract

Two existing tests exercise the in-process Play window using the macOS
destination, which now selects the out-of-process Window Play session
on main. The test process cannot stand in for the native player. Keep
the in-process assertions and select a destination that still uses
that path. Window Play channel tests cover framing and process primitives.

Two AdaScript draft tests fail on macOS temporary paths. Directory
enumeration and the source directory can have different canonical
prefix spellings. Dropping components by count produces
`Sources/Sources/<file>`. Resolve both prefixes before computing
the relative path and retain the existing checks on symbolic links,
containment, included sources and file paths.
