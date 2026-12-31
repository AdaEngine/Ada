# One log record per AdaScript print call

- **Slug** — `script-print-forwarding`
- **Fixed** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Summary

Combine the arguments once before calling the native print function. Each message uses the normal per-call UTF-8 limit. Reuse the same source fragment when removing output support for community scripts. Keep the existing put behavior.

## Changes

| File | Change |
| --- | --- |
| `Sources/AdaScripting/AdaScriptStandardLibrary.swift` | Runtime fix |
| `Tests/AdaScriptingTests/AdaScriptStandardLibraryTests.swift` | Extend the regression to check record count, mixed arguments and community scripts |

## Tests and local verification

Run `swift test --no-parallel --filter "AdaScriptStandardLibraryTests|AdaScriptQuerySlotTests"`. The original call produced separate messages for two strings and leaked a trailing argument after the first argument reached the byte limit. The corrected log contains exactly four entries. Empty output stays silent, numbers convert to text, a multibyte character is never split and community scripts cannot log. See [verification](test.md) for the actual result.

## Scope and user documentation

The existing behavior is covered by the public API and the original tests. No new settings, file formats or authoring steps are required.
