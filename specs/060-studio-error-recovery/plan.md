# Implementation Plan: Project error recovery

## Summary

Keep one terminal outcome per run and add local actions to the existing desktop notification surface. Follow the approved preview and the existing chat permissions. No new dependencies or remote services.

## Technical Context

Swift 6.2, desktop AdaUI, Windows and macOS, Swift Testing in Editor/Tests/AdaEditorTests. All edits belong to the separate Editor package and its existing DocC guide.

## Constitution Check

Keep mutable presentation on MainActor and send immutable diagnostics to tooling. Preserve stable Activity identity, project isolation, explicit consent and cancellation. Avoid changing unrelated editor work, OS delivery contracts and shared caches.

## Project Structure

1. Editor/Sources/AdaEditor/Tooling and UI/Editor own the failed step, operation lifecycle, single terminal report and scoped command options. Notifications owns local suggestions, stale guards and update/resolve semantics. Keep retry and assistant execution inside the live project.
2. Reuse Studio chat with a bounded typed summary. Keep log access local. Localize the card through Assets/Localization and adapt the existing notification stack to actual content height.
3. Exercise Swift Testing regressions before and after the change, then render the approved states on Windows and macOS in both languages. Check no duplicate events, stale actions, untrusted prompt tokens or global configuration changes.

## User documentation

Update Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioNotifications.md. Verify navigation from Sources/AdaEngine/AdaEngine.docc/AdaEngine.md and Editor/Documentation/Notifications.md, the retry, log and draft example, and DocC generation. Run contribution gates and independent review.
