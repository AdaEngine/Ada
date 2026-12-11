# Verify Studio dependency resolution

- **Result**: verified

The original Windows contributor run failed during SwiftPM resolution with conflicting Yams requirements `3709e2865` and `fb676da`. The adjacent AdaMCP checkout still had the older requirement during verification.

- `swift package --package-path Editor --scratch-path .build-tools/align-yams-revisions-red resolve` exited successfully with the pinned remote AdaMCP. The workspace checked out a single Yams revision, `3709e2865`.
- The same command with `--force-resolved-versions` passed against the final lockfile and preserved swift-system 1.6.4.
- Resolution with explicit local AdaMCP and engine paths passed when AdaMCP used the shared Yams revision.
- The developer CLI suite ran 50 tests with two skips. Bash syntax validation passed for the standalone launch script.
