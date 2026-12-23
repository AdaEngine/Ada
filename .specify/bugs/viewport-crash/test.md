# Bug Verification: Windows frame deadline crash

- **Slug**: viewport-crash
- **Tested**: 2026-12-23
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

## Summary

Reproduced the reported error in the original debug Studio and repeated project launch with
the corrected binary in the same staged installation on Windows 11 with Vulkan (RTX 4070).

## Checks Performed

| Check | Command / Action | Result | Notes |
| --- | --- | --- | --- |
| Original failure | Launch Medival-God with the original binary | Reproduced | Exit 0xC000001D consistent with both dumps. |
| Reproduction after repair | script/test_windows_frame_timer.ps1 with the same project | Pass | Real Win32 project window acknowledged WM_NULL and closed with exit 0. |
| Regression repeat | Run the same script again | Pass | Kept the same 40 second observation interval. |
| Build and lint | Swift 6.3.1 debug AdaPlatform compilation, Studio relink and strict SwiftLint | Pass | One changed Swift file. |

## Output Excerpts

    Studio exited during project opening (0xC000001D)
    # Responsive project window after 40 seconds.
    ok 1 - Windows Studio frame timer

## Residual Risks

The test exercises the project through --editor-project with a hidden window. It does not
exercise interactive resizing, opening every scene, or running a game. The editor build
printed a Swift internal JSON decoding diagnostic, as on previous builds. The compiler and
linker exited successfully. Broader checks are tracked in the separate contribution report.

## Recommendation

The native startup regression is resolved in this build. Track repository-wide approval
separately from the incident reproduction.
