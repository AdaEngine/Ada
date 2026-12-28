# Bug Fix: Adapt Windows SwiftPM logs for SwiftLint

- **Slug**: windows-swiftlint-compiler-log
- **Assessment**: ./assessment.md
- **Status**: applied

The contributor adapter writes a derived Windows analysis log. It uses SwiftLint's
expected driver spelling and converts path arguments to forward slashes with
escaped spaces. For SwiftPM source lists, it expands the recorded Swift filenames
so SwiftLint can find files in paths containing spaces.

The original log and source lists remain available as build evidence. The
adapter still requires compiler evidence and analyzer output for every changed
file. Both analyzer rules use the derived log. The macOS and Linux paths retain
their existing behavior.
