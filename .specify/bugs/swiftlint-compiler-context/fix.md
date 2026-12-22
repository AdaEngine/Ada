# Match SwiftLint analysis to the Swift build

Use the macOS SourceKit from the toolchain recorded in the Swift build log. Use individual compiled paths to verify that each changed module source has a compiler command. SwiftPM evaluates changed package manifests separately.

Run the file-local SwiftLint rules on changed source. For the collecting unused-declaration rule, include unchanged files actually compiled by the engine or Editor build, then report findings on changed files. Both analysis invocations validate changed-file coverage.

Remove the unused render error enum and imports left by it. Fold the single Windows renderer check into its caller, and qualify the Apple stack-size calls so their Darwin dependency is explicit. Rebuild the generated web contract with the resulting Studio binary.
