# Swift Engineering

Read the root and nearest `AGENTS.md`, the owning package manifest, and `.swiftlint.yml`. Swift 6.2
is the language mode. Resolve the compiler pin from `Tools/ada-toolchain.json`. When prose and lint
configuration differ, identify the discrepancy and follow the project's written requirements.

## Isolation and ownership

- Default to actor isolation. Use `@MainActor` for UI, platform glue, and app lifecycle. Preserve
  `WorldActor` boundaries. Use `@globalActor` for domain synchronization.
- Prefer Sendable values, `@Sendable` captured closures, structured tasks, and explicit `await`.
  Isolate cross-actor writes. Avoid detached tasks unless their safety is documented. Use async
  APIs instead of sleep or busy-wait on a thread.
- Avoid global mutable state. Use actors, locks, or appropriate atomics such as `ManagedAtomic`.
  Require a specific lifetime or synchronization argument for `@unchecked Sendable` or
  `nonisolated(unsafe)`. A C handle does not become Sendable through a Swift wrapper.
- Prefer typed errors and explicit failure paths. Avoid `fatalError` or `precondition` except for
  real invariants. Use `assertionFailure` for unreachable debug paths. Validate C return codes and
  cleanup on error and cancellation.
- Prefer value types, explicit ownership, and allocation-free hot paths for ECS. Keep queries,
  reflection, and copy-on-write costs out of frame loops where possible. Avoid retaining unsafe
  storage pointers across structural changes. Use classes for identity or shared ownership.

## API and style

- Implement behavior in the narrow owning module. Use minimal sorted imports, platform conditionals,
  and existing SPI conventions (`Internal` or `Runtime` where already used).
- Respect the 190-character line length and SwiftLint multiline arguments and parameters. File length
  warns at 600 lines and errors at 1200. Type bodies warn at 300 and error at 400.
- Use lower camel case for values/functions and upper camel case for types. Use uppercase underscore
  names only for required constants. Type names normally span 3–40 characters, with an error at 50.
  `ID`, `iPhone`, and underscores follow the configured exceptions.
- Prefer structs for value types and final classes for non-inheritable reference types. Scope access
  intentionally using `private` or `fileprivate`; favor internal access and expose public API only
  when necessary. Use `@discardableResult` for fluent `Self` returns. Document non-obvious public
  behavior. Preserve source compatibility unless redesign was agreed. Follow neighboring
  `borrowing` and `consuming` conventions.
- Avoid force unwraps and prefer `do`/`try`/`catch` to `try!`. Avoid erasing error types in catches where
  practical. Follow the [rules in `.swiftlint.yml`](../../.swiftlint.yml), including `sorted_imports`,
  `force_unwrapping`, `untyped_error_in_catch`, `type_contents_order`, and `modifier_order`. Analyzer
  rules include `capture_variable`, `unused_declaration`, and `unused_import`. Lint and analyzer
  execution are distinct checks.

## Verification

Use Swift Testing (`import Testing`, `@Suite`, `@Test`, `#expect`, `#require`) for added or migrated
package tests. Do not introduce new XCTest tests in `Tests/`. Prefer descriptive names and respect
`yoda_condition` and `optional_enum_case_matching`. Exercise the production path and failure behavior.
Concurrency changes need access, cancellation, and lifetime cases where material. Macro and public
API changes need downstream compile validation. Use the repository benchmarks on a quiet machine
for performance claims.
