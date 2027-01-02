# Decisions for AdaScript availability

## Source selection

Use the shared analysis lexer to distinguish real line directives from comments and strings. Preserve original line separators and UTF-16 columns with whitespace for inactive text. A bounded Boolean parser handles the directive grammar without executing script expressions. Ordinary language declarations are still processed by the existing parsers. A text replacement over individual lines would misinterpret block comments. Selecting after module graph creation would retain disabled imports and the native backend's static-declaration check would choose the wrong runtime.

## Version and role

The engine has a mutable legacy version on `Engine.shared` in AdaPlatform. The compiler core has no platform dependency. Share an immutable release identity with staged SDKs and keep old or absent metadata conservative. Studio already reads bundle and installation metadata for the CLI. Accept only numeric release versions and the release tag formats that Studio recognizes. Restrict Studio to explicit tool, command and generator hosts. Windows game export reuses the Studio executable, so process identity cannot establish this role.

## Validation and execution

Reuse symbol identities in `AdaScriptReferenceIndex` for direct use diagnostics, including imports and shadowing. Attach failures and warnings separately from optional type checks. Maintain checks on indirect entry to a marked function. Evaluate runtime facts on the device when preparing interpreted code and through an immutable native host binding when compiling ahead of time. A runtime condition cannot substitute for stripping. Community validation must see authored code before compiler-generated privileged guards.

## Distribution

Several paths preserve script text, including generated Swift, AOT source staging, Web Player, Windows and Apple game bundles. Select at their shared input boundaries and exclude duplicate raw scripts from resource copies. The target overrides the build host. Portable transfers can partially evaluate a condition with a known configuration while leaving target decisions to the receiver. SwiftPM has a separate host generator. Prefer target compilation conditions or explicit destination inputs over using host tool compilation flags. No new runtime dependency or edits to vendored compilers are required by the design.
