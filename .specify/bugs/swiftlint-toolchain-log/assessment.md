# Bug assessment — SwiftLint toolchain selection from compiler logs

- **Source**: Ada #259 publication check, Editor strict analysis
- **Verdict**: valid
- **Result**: in-contract

SwiftPM can interleave command output. An Editor build contains a compiler
line appended to a clang link line. The selector mistakes the entire
prefix for an additional Swift toolchain. It then leaves SourceKit to
choose the Xcode default toolchain, which cannot import modules compiled
by the selected Swift 6.3.2 toolchain.

Use the executable at the start of each compiler invocation to identify
Swift toolchains. Preserve support for quoted paths and retain explicit
selection when exactly one Swift toolchain is identified.
