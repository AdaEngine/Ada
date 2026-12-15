# Verification of Windows compiler log support

- **Result**: in-contract

A real Windows Swift 6.3.1 compile of a single source and SwiftLint 0.65.1 analyze on its log both exit successfully. The latter reports zero files. The full analysis correctly blocks on missing coverage. The publication planner currently detects only a missing executable, so it cannot route this unsupported native log format to its mandatory macOS job. Detect the specific zero-coverage capability on an independent, successfully compiled probe before planning publication. Keep the full checks unchanged. Never convert failed checks, missing mappings, ambiguous output, or partial source coverage into successful results.

The same job needs a platform command for edits to shared Studio controls. The Windows workflow unit suite also reproduced a Darwin fixture failure because compiler paths in that fixture used the host separator. Preserve all path and declaration coverage assertions.
