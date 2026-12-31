# Implementation Plan: iPad Voice Mode

## Summary

Extend the shared speech API to iPad Studio. Keep the desktop release independent. Consume reviewed data through the Store and compile the recognizer into Studio.

## Technical Context

Swift 6.2 language mode. AdaAudio owns the provider and session. AdaEditor owns platform permission, input, menus, installation and the draft. The external TinyASR-Plugin repository owns static XCFramework compilation and data packaging. Test Swift components on the available host and require macOS, simulator and device evidence for iOS.

## Constitution Check

Approval covers the English specification at revision 641120398ec3e6e0896569a58041a28a32559a319bc91b315d78b8e996a20894 and the rendered iPad proposal. Use existing AdaUI controls, theme, localized strings, Swift Testing and the contribution runner. No changes to unrelated projects, custom microphone monitoring or automatic submission.

## Project Structure

1. StudioTools and AdaEditorTests verify a bounded data-only archive, install and revalidate it. Store downloads use the approved item identity, release hashes and atomic replacement (FR-003).
2. The plugin producer builds static device and simulator slices from reviewed sources. Editor/Package.swift links the XCFramework only for Studio builds. Verify IPA staging, Mirror exclusion and game exports (FR-002).
3. Mobile input and StudioTools own permission, conversion, native session, transcript decoding, cancellation and finish. Keep the API generic and preserve system recognition (FR-004 through FR-006).
4. MobileEditorVoicePanel and EditorAgentSidebar share the iPad UI and preferences. Update English and Russian, preserve user text, keep the microphone off during download, and require explicit Send (FR-001, FR-006).
5. Update StudioAgentInterface.md and StudioGuide.md. Exercise “Add a bridge”, correction, cancellation, model removal and Apple Speech. Regenerate offline documentation and verify navigation and DocC.

## Complexity Tracking

Native code must be present at signing. The mobile app cannot run the desktop extension. Retain the existing system path outside iPad Studio. Treat archives and downloaded bytes as untrusted.

## AdaEngine Validation

Run Red → Green → Refactor against the real installer and producer. Inspect actual Store bytes and both release archives. Exercise offline, locale, accessibility, interaction and lifecycle scenarios in SC-001 through SC-004. Repeat applicable contribution checks and independent review. Track missing platform results separately.
