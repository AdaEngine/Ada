# Bug Verification: Studio builds Storm Pass from the checkout

- **Slug**: storm-pass-studio-package
- **Tested**: 2026-12-21
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

## Summary

The installed Windows editor loaded all three Swift targets and its Build Project command succeeded. The package no longer gains a second AdaEngine dependency.

## Checks Performed

| Check | Command / Action | Result | Notes |
| --- | --- | --- | --- |
| Reproduction (post-fix) | Open Storm Pass in Ada Studio, inspect Package.swift and run Build Project | pass | Build complete, exit code 0. The initial CRLF manifest SHA-256 remained DF032AFD1EC509A56190E66170E42F19239B38FFE3B5EE7F43D12364EC8D456D. |
| New regression test | Swift Testing, openingShowcaseKeepsCheckout | pass | Focused package compiled the production manifest editor. Two consecutive calls left the package intact. |
| Resolution | swift package --package-path Showcases/StormPass dump-package | pass | One local AdaEngine checkout. |
| Build | swift build --package-path Showcases/StormPass --skip-update | pass | Debug linked the player. A partial repository cache was populated from local pinned checkouts before building. |
| Existing tests | swift test -c release --package-path Showcases/StormPass --filter StormPassTests | pass | 25 tests including imports for all six GLBs. |

## Limitations

Validation used Windows with Swift 6.3.1. The isolated regression check does not exercise all editor tests.
