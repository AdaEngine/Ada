# Tests — Linux playtest resident memory

- **Result**: verified

The standalone reproduction uses the unmodified Linux function body from
`EditorPlaytestStats.swift`, Foundation and Glibc, and the same Swift 6.3.2
Linux toolchain as CI. Before the fix, the compiler diagnosed the invalid
conversion, matching the Ubuntu Studio log. After the fix, the same recipe
compiled and verified a positive resident byte count against the running
process's real `/proc/self/statm`.

The regression prevents compilation, so it cannot produce a running test
assertion before the fix. The regular Ubuntu Studio workflow builds the
containing target before running the native worker integration tests.
