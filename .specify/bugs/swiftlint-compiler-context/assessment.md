# SwiftLint analysis loses compiler and reference context

- **Result**: in-contract

The engine build compiles with Swift 6.3.2, but the analyzer independently selects Xcode's SourceKit 6.3.3 and times out on incompatible modules. Manually matching SourceKit exposes false positives from collecting unused declarations only within changed Swift files. For example, the renderer protocol is used in the unchanged RenderEngine and the path tracer's cache setup is called from its unchanged extension. Analysis must still report genuinely unreferenced declarations and imports in the published files.

Reuse the existing full-context declaration analysis used by Editor for the root Swift package. Select source files present in the relevant build log, report findings on changed files, and match the analyzer to the macOS compiler in that log. Repair genuine engine findings separately.
