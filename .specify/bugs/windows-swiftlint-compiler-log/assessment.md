# Bug Assessment: SwiftLint cannot analyze SwiftPM logs on Windows

- **Slug**: windows-swiftlint-compiler-log
- **Verdict**: confirmed
- **Result**: in-contract

The Windows Ada Review compiled the changed Swift test with the pinned compiler.
SwiftLint 0.65.1 reported zero analyzed files from that build log and Ada rejected
the missing coverage. The same test was analyzable from valid compiler arguments
on Windows. SwiftPM writes the driver as `swiftc.exe`, uses Windows path
separators, and can pass input sources through a response file.

Adapt the Windows command representation before passing it to SwiftLint. Keep
the original build log, the selected files, coverage checks, and both analyzer
rule passes. Retain the existing macOS and Linux behavior. Verify the adapter with
an actual Windows SwiftPM log and exercise the full Studio suite with the built
AdaScript compiler in the existing isolated worktree.
