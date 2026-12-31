# Feature Specification: Offline prompt dictation with TinyASR

**Work item** `086-desktop-tinyasr` · **Created** 2026-12-30 · **Status** Draft for human approval

A creator using Ada AI on Windows or Linux can speak into the composer, correct the text and send a normal prompt. A downloadable TinyASR extension supplies local recognition through a reusable engine API. Installing Studio or exporting a game adds no speech models.

## Clarifications

### Session 2026-12-30

- **Which hosts should the first release support?** The creator selected Ada AI on Windows and Linux with a shared engine API.

## User Scenarios & Testing

### User Story 1 — Dictate part of a prompt (P1)

A creator has typed “Add a bridge.” and attached a scene reference. They choose English, click the microphone, say “Put lights on both sides”, pause and select **Done**. They correct “lights” to “lanterns” before sending.

**Independent test.** With the extension enabled and the network disconnected, repeat in the Agent workspace and the Agent Chat sidebar. Speech appears during recording. A pause never sends a request. Done releases the microphone and leaves one editable insertion with the reference intact. Undo restores the original draft. After reconnecting, only an explicit Send or ordinary submission shortcut sends the reviewed prompt.

### User Story 2 — Install only when needed (P1)

A creator without a speech package clicks the microphone, downloads a signed ZIP and uses **File → Install Extension from File…**. Studio shows the publisher, platform, version, supported languages and local audio use. The creator enables the release for this project and starts dictation explicitly.

**Independent test.** Install on clean Windows and Linux machines without a development toolchain. Each host offers its own download. An archive for the other OS is rejected. Dictate in Russian after disconnecting. Disable or remove the package and continue typing. A bad update preserves the working release. A valid replacement requires fresh consent.

### User Story 3 — Reuse recognition outside chat (P2)

An engine developer can send audio from a host they control through the same speech session interface as the composer. The host chooses the provider and controls capture.

**Independent test.** A standalone Swift consumer imports AdaEngine, supplies a provider and feeds a permitted speech sample without a window, microphone or agent account. It receives replaceable previews and one final string. A second run cancelled mid-stream produces no final text.

### Edge Cases

- Silence, microphone denial, missing device, device loss, dropped frames, invalid model, worker failure or timeout leave the draft intact and provide a specific recovery action. Retry requires an explicit user action.
- Changing conversation, closing the project, losing application focus, revoking consent or replacing the package stops capture and discards late results. A second window cannot take over an active microphone.
- A draft revision change cancels the pending insertion. Preserve newer edits. Reject selections intersecting protected inline references with guidance to move the caret.

## Requirements

### Functional Requirements

- **FR-001.** Studio on Windows x64 and Linux x64 accepts a separately versioned signed speech extension for the current host. Validate the publisher, signature, files, compatibility and current project grant before launch. The extension must remain optional for typing, existing animation tools, Play and export.
- **FR-002.** The creator selects one of Russian, English or Ukrainian per recording. Remember the selection on this device. Start with the matching interface language where available. Never start listening on install, project open, agent instruction or language change.
- **FR-003.** Show preparation, listening, elapsed time, tentative text and finishing. Done stops capture immediately and waits for buffered words. Escape or Cancel discards the entire take, even while finishing. No pause, transcript or error can trigger agent tools, submission, command completion or another recording.
- **FR-004.** Insert at the saved caret or replace selected plain text once. Preserve surrounding text, word spacing, Unicode, attachments, annotations, code context, mode and other conversations. Keep the original draft unchanged until success. Return focus to the prompt after completion or cancellation.
- **FR-005.** Recognition works offline after installation. Keep voice data in memory only. Exclude audio and speculative text from history, diagnostics, telemetry, temporary files and network traffic. The finished text follows ordinary draft and submission rules. No cloud recognition fallback.
- **FR-006.** Expose availability, supported languages, session start, audio input, replaceable text previews, finish and cancellation through a provider-independent engine contract. Make terminal outcomes mutually exclusive. Missing providers must leave ordinary audio available.

### Key Entities

- **Installed release** — verified publisher, version, target, recognizer, language pack and voice detector. The grant belongs to one project and release on this machine.
- **Dictation session** — one owner, language, release and capture lifetime. The composer tracks the original conversation, draft revision, insertion range and temporary preview separately.

## Success Criteria

### Measurable Outcomes

Run all four checks independently on staged Windows x64 and Linux x64 Studio builds. Include live microphone use on both desktops. Document the reference PC, OS, capture device and audio backend with each result.

1. Complete ten warm recordings of 5–15 seconds per language offline. At least nine per language show words before Done and produce an editable result within two seconds of Done. Record cold start separately. Compare the transcript with a human reference, including prompts with engine terms and varied pronunciation. Report errors without assuming published benchmark accuracy.
2. Across both chat surfaces, test insertion, selection, Undo and cancellation with a prefilled draft and attachment. Observe zero duplicate inserts, unsolicited sends, stale writes or retained recordings. Confirm microphone release on every exit path.
3. Reject tampered, incompatible and unapproved releases before use. Verify offline operation, zero speech-provider network requests, unchanged game exports and continued use of a previously installed animation extension.
4. Verify the standalone consumer, cancellation and unavailable-provider behavior. Inspect both chat surfaces in English and Russian at narrow and normal widths with keyboard navigation, text scaling and reduced motion.

## Assumptions

The proposed architecture for Windows and Linux is x86-64, matching the existing signed extension hosts. ARM64, macOS, web, AdaScript game bindings, shipping a recognizer in exported games, automatic language identification, continuous conversation and spoken replies are separate scope. Existing mobile system dictation and speech output remain unchanged. The two-second target is a proposed acceptance threshold, pending measurement.

## AdaEngine Design

### Ownership and compatibility

- **AdaAudio** owns the public speech provider and session contracts exposed by AdaEngine. A host supplies a provider and audio chunks. Opening a session never opens a microphone implicitly. Each preview replaces the previous full preview. Finish yields one complete transcript. Cancel frees resources and invalidates outstanding callbacks. Provider-specific files, installation, chat state and permissions stay outside this contract.
- **AdaEditor** owns microphone capture, the signed provider adapter, project consent and draft edits. Share the existing desktop composer and session draft mechanisms. During an active take, keep the prompt read-only, suppress suggestions and submission, and keep Cancel available. Block starting while an agent turn is running. Use the existing Send path after review.
- **Studio extensions** currently require an animation panel and a rig-to-clip job. Add a distinct `speech.transcribe` capability with its own validation and bounded audio stream. Reuse verified installation, release revalidation, project grants and process supervision. A speech package requires no animation permissions, panel script or project data. Preserve existing animation package compatibility. Restrict voice activation to the reviewed first-party publisher. Native execution requires trust in the publisher. A process boundary alone cannot enforce offline behavior.
- **Downloadable packages** pair the same provider version and model data with a native executable for each platform. Publish separate signed `windows-x64` and `linux-x64` archives containing the worker, `en-ru-uk` pack, Silero VAD and notices. Link the matching release from Studio. Keep the existing 128 MiB package limit. Ship a compatible Studio host once, then allow independent compatible provider updates. The proposed [game runtime extensions](../077-native-runtime-extensions/spec.md) run in the game process and would not supply editor dictation.
- **Host differences** stay within the existing per-user extension store. Check the Windows executable or Linux ELF against the declared target and grant execute permission only to the verified Linux worker. On Linux, explain how to restore a missing Zenity file picker and report a non-executable installation location separately from an audio failure. Test installation from a path with spaces and non-ASCII characters on both hosts.

### Proposed voice input API

| Public surface | Host-visible behavior |
| --- | --- |
| `SpeechRecognitionProvider` | Report availability and language codes. Create a session with `start(language:)` or return an actionable error. |
| `SpeechRecognitionSession.append(_:)` | Accept ordered `AudioCaptureChunk` values from the host. Reject unsupported formats and report overload instead of silently skipping audio. |
| `session.previews` | Stream the current text for this take, including earlier phrases. Preview updates never append a second copy of the same words. |
| `session.finish()` | Drain input, end previews and return one final string or an error. Empty speech leaves the selection untouched. |
| `session.cancel()` | Discard pending input and close the stream. Cancellation during finish suppresses the result. Repeated cancellation is safe. |

The public contract has no dependency on Studio or TinyASR. In this release Studio supplies the TinyASR provider. A different host supplies its own provider and never inherits Studio's extension grants.

### Audio and recognition

Studio starts capture only after an explicit user action and worker readiness. The existing microphone permission helper reports unsupported on both Windows and Linux. This result cannot decide device availability. Handle actual device open and start results, distinguishing denied access from a missing device where possible. Convert AdaAudio's mono Float32 48 kHz chunks to the [TinyASR input format](https://github.com/dkaraush/tinyasr/blob/main/include/tinyasr.h) of mono Float32 16 kHz with stateful anti-alias filtering. Use bounded in-memory transport, keep inference off the UI and capture threads, and stop consumption explicitly. Drain queued audio on Done and discard it on cancellation. Treat the end of a phrase as a recognition event only. Avoid automatic letter substitutions. Assess optional vocabulary hints separately using engine terms.

### Composer proposal

![Six shared Windows and Linux composer states for dictation](dictation-v1.png)

Revision 1 is proposed for approval (PNG SHA-256 `caf971fd72a2768b9ce88258c5289b493952f097e7e9af77c69a315b7c6b5fac`). Follow the existing compact desktop footer, Open Sans, Material Symbols and editor theme. Keep language and microphone next to Send. While recording, use the same space for Cancel and Done. Keep recording status visible independently of color or animation. Use localized names, tooltips, visible keyboard focus and a language menu that returns focus on dismissal. Allow the configuration strip to scroll and feedback to wrap before hiding actions.

### Distribution and documentation

Pin compatible revisions and file digests from the [TinyASR repository](https://github.com/dkaraush/tinyasr#license) and [Telegram model collection](https://huggingface.co/TelegramMessenger/TinyASR/tree/main/models) covered by Apache 2.0. Include the [license](https://www.apache.org/licenses/LICENSE-2.0), retain applicable notices and attribution, mark changed upstream files and include [Silero's MIT notice](https://github.com/snakers4/silero-vad/blob/master/LICENSE). Review the packaged artifacts and dependency licenses before release.

Expand [StudioAgentInterface.md](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioAgentInterface.md) with setup, privacy, the bridge example, correction, cancellation, uninstall and recovery. Link from [StudioGuide.md](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioGuide.md). Explain the public contract and a runnable consumer in [EngineAudio.md](../../Sources/AdaEngine/AdaEngine.docc/Articles/Guides/EngineAudio.md) and check [DocC Topics](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md). Verify both examples, build DocC, check guide navigation with `python scripts/check-docc-guides.py` and regenerate and check the Studio offline guide using `python Editor/scripts/update-offline-documentation.py` followed by its `--check` mode.
