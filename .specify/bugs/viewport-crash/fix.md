# Bug Fix: Windows frame deadline crash

- **Slug**: viewport-crash
- **Fixed**: 2026-12-23
- **Assessment**: ./assessment.md
- **Status**: applied

## Summary

The background dispatch timer now explicitly uses a sendable closure. It captures the wake
continuation alone. The Windows application still handles Mado events and frame scheduling on
the main actor. No Mado package or frame cadence change was necessary.

## Changes

| File | Change | Notes |
| --- | --- | --- |
| Sources/AdaPlatform/Windows/WindowsApplication.swift | Modified | Prevent actor inference on the global timer callback. |
| script/test_windows_frame_timer.ps1 | Added test | Exercise the packaged native editor and its real dispatch queue. |

## Tests Added or Updated

Run the PowerShell test with -Studio pointing to a staged debug distribution and -Project
pointing to a test project. The script starts a hidden process, checks that the project window
processes a message after multiple frame deadlines, and sends a close request to that window.

## Local Verification

The original Windows executable exited with 0xC000001D. With the new AdaPlatform object
linked into Studio, the same project window responded after 40 seconds and closed normally.

## Deviations from Assessment

None.

## Follow-ups

Keep native window startup coverage in addition to the mounted viewport checks.
