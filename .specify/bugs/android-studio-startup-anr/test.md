# Bug Verification: Android Studio cold launch

- **Slug**: android-studio-startup-anr
- **Tested**: 2026-12-30
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

## Summary

The original focus timeout did not recur on the final Android 15 x86_64
debug APK. The old APK reproduced the focus ANR under contention twice,
including on a later rollback. Existing projects remained installed.

## Checks performed

| Check | Result | Observation |
| --- | --- | --- |
| TDD cold start on dedicated emulator | Pass | Original 4.36 s failed the 3.5 s guard. Green and refactor runs passed. |
| Three cold starts, no synthetic load | Pass | Native window to active frame 0.756, 0.971, 0.884 s. First emulator buffer exports 1.857, 2.190, 1.965 s after window readiness. Screenshots confirmed the project list. |
| Three busy loops on three emulated cores | Pass | Original 7.250 s to active frame with focus timeout at 5.003 s. Final 1.795 s, first buffer export 6.785 s. The list was visible at the 9 s screenshot from launch. No ANR. |
| Input and app lifecycle | Pass | Opened a project immediately, sent a key while loading, returned early to the list and opened Settings. Rotation, Home and resume kept the session alive. |
| Mobile game build and Play | Pass | Sky Sprout rendered in Play and resumed. The 3D test project entered Play. |
| Android tooling | Pass | All 32 tests including the device test passed with a canonical temporary path. Windows short-path TEMP initially tripped the extension staging test. |
| Packaging and static checks | Pass | APK signature and alignment verified. Scoped diff, content, secrets, Python lint and analysis, and SwiftLint passed. |

## Residual risks

The active-frame marker precedes first layout. Under sustained CPU saturation
the screen can still take several seconds to appear. The desktop Two Rooms
CSG fixture displayed only the sky in Android Play on the original and fixed
APKs. Its geometry, a live Community download, physical ARM64 devices and
other platform builds are outside this verification. This report verifies
the launch reproduction and does not attest cross-platform release readiness.
