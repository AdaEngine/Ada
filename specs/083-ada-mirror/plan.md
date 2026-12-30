# Ada Mirror implementation plan

## Summary

Extend the shared remote preview path with an independent Android launch role and the approved connection screen. Retain the current desktop workflow and update iOS metadata.

## Technical context and ownership

Swift 6.2 language mode. Editor/PlayerConnect owns the ordered TCP channel, session and tests. Share the existing Windows framed channel with a POSIX socket backend for Android. Use shutdown plus retained descriptors to unblock outstanding reads without descriptor reuse. Keep the Apple Network transport. Advertise the actual listening port via Android NSD, with direct LAN fallback and generation-safe shutdown.

Editor/Platforms/Android owns launcher selection, activity callbacks and packaging via the existing Android tool. Build a distinct AdaMirror library and org.adaengine.player APK. Keep Studio settings, intent filters and app state separate. Validate the build on the matched WSL Swift 6.4 and Android SDK, x86_64 emulator and ARM64 phone.

Editor/Sources/AdaEditor/Player owns the shared AdaUI surface and lifecycle, localised state presentation, portable validation and session cleanup. Apply design v1 from spec.md using existing assets and controls. Keep the saved destination and Bonjour identifiers stable. Use the same dialog on Apple and Windows with manual address support.

## Constitution check

Approved spec hash dcb6ed5a8331e8b4e117b0ae1c4125610357d1a37cc0e9d811272455db83a3df. Preserve simultaneous work. Run gates against an isolated copy with task files only. Keep real device checks separate from protocol and build checks. No change to wire format or engine rendering.

## Project structure and documentation

Keep the user walkthrough in Sources/AdaEngine/AdaEngine.docc/Articles/Guides/PlayerPreview.md. Retain the root Topics link, add navigation from Articles/Studio/StudioBuildExport.md, correct StudioAndroidMobile.md and update offline docs. Verify a tap, logs, updated run, Stop and fresh connection. Check DocC build, guide links, offline snapshot and EN/RU parity.

## Complexity tracking

Share session handling and runtime with the iOS app. The separate Android identity and lifecycle prevent an editor from accidentally accepting projects. Never claim a forwarded port proves LAN discovery.

## AdaEngine validation

Start with failing host status and Android packaging tests, record Red, Green and Refactor. Run Swift Testing for PlayerConnect, project packaging and localisation, Android packaging tests, UI checks against preview.png, end-to-end play on actual devices, contributor preflight, Review and independent review. Capture limitations before Done.
