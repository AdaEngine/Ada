# One log record per AdaScript print call verification

- **Slug** — `script-print-forwarding`
- **Tested** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

Run `swift test --no-parallel --filter "AdaScriptStandardLibraryTests|AdaScriptQuerySlotTests"`. The original call produced separate messages for two strings and leaked a trailing argument after the first argument reached the byte limit. The corrected log contains exactly four entries. Empty output stays silent, numbers convert to text, a multibyte character is never split and community scripts cannot log.

## Checks performed

Windows x86_64, Swift 6.3.1. The repeated focused Swift Testing runs passed.

> Test run with 15 tests in 2 suites passed

Other platforms require their own checks.
