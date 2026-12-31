# Implementation Plan — TinyASR desktop dictation

## Summary

Ship a provider-neutral streaming contract, local speech worker and independent release packaging. Connect them to a user-initiated take in the existing desktop composer. See [the approved design](spec.md), [wire contract](contracts/worker.md) and [validation guide](quickstart.md).

## Technical Context

Swift 6.2 language mode. Windows and Linux x64. Keep the CPU recognizer and models out of Studio, SwiftPM dependencies and game exports. Use the existing signed ZIP store and native process facilities. Use per-session framed pipes with bounded request/response sizes. Maintain filter history between 48 kHz mono chunks. The pinned TinyASR C API accepts 16 kHz. Handle cancellation independently of blocked I/O.

## Constitution Check

The user approved revision a975eafb40a189da4234f66d8d743e4d745216e476aafa66b09e7aa3967c2c0f and its rendered proposal. The PR normalizes line endings and removes a trailing empty line from that specification. Reuse Studio chrome, symbols and localization. Keep shipped keys public only. The follow-up request authorizes an engine pull request, a separate public plugin repository and Asset Store publication. No background recording. Preserve the active checkout and use the isolated validation checkout for the task evidence.

## Project Structure

1. AdaAudio and AdaAudioTests own provider/session types, inputs, previews and terminal semantics (FR-006).
2. [AdaEngine/TinyASR-Plugin](https://github.com/AdaEngine/TinyASR-Plugin) owns the native process and reproducible package. StudioTools and AdaEditorTests own authorization, installation, process lifecycle and audio transport (FR-001, FR-005).
3. AdaEditor Agent and UI/Editor own the draft, microphone and shared localized controls. Check both desktop surfaces, focus and undo (FR-002 through FR-004).
4. Update StudioAgentInterface and EngineAudio, link from StudioGuide and AdaEngine Topics. Keep the developer agent reference and offline snapshot accurate.

## Complexity Tracking

The existing animation contract must continue to work. A separate capability keeps models, executable trust and streaming semantics out of script permissions.

## AdaEngine Validation

Run focused Red → Green → Refactor cycles, producer tests, Windows and Linux native worker probes with real speech, editor and engine suites, staged UI and microphone checks, guide navigation, DocC and offline generation. Record timing, errors and unavailable checks. Require independent review after convergence. Never substitute a mock for a platform result.
