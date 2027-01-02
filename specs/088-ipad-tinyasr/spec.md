# Feature Specification: Offline Voice Mode on iPad

**Work item** `088-ipad-tinyasr` · **Improvement** · **Status** Proposed

Use TinyASR on iPad through the shared AdaAudio speech API. Download the models once from Ada Asset Store. Keep Apple Speech available and let the user choose which service processes speech.

## Clarifications

### Session 2026-12-31

The creator requested a native TinyASR library in the Studio IPA, a separate data-only download from Ada Asset Store and Apple Speech as an alternative. This extends [desktop dictation](../086-desktop-tinyasr/spec.md) on iPad only. The Windows and Linux extension remains a separate download. The creator chose TinyASR as the default. The other interaction and distribution details are proposed for approval.

## User Scenarios & Testing

### User Story 1 — Choose a recognizer (P1)

Open Voice with Ada from the regular iPad Ada AI composer or the Mobile Studio chat. Both entries share one preference. Default to TinyASR whenever no provider has been chosen. Remember an explicit choice, including Apple Speech, across launches. The first visit exposes both providers before starting capture. Switching is deliberate and available while idle. The Apple path uses the existing system language and recognizer. The interface explains that Apple Speech may use the network.

### User Story 2 — Install offline data (P1)

Choose TinyASR, review the languages and size, tap Download, and observe progress. Cancel and retry without opening the microphone. After a successful installation, the models persist across launches. A failed install retains the last valid release. From voice settings the user can see version, remove the data, retry, or choose Apple Speech. Deleting the models keeps the composer usable. Switching providers never starts another recording or sends audio to the other provider.

### User Story 3 — Dictate and review (P1)

With no network connection, select English, Russian or Ukrainian. Tap the existing voice bubble to start, speak, review the changing preview, then tap Done. Edit the resulting draft. Only an explicit Send submits it. Cancel, leaving the project, switching chats, interruption, backgrounding and microphone loss discard tentative speech. A late callback cannot change another draft. Existing spoken replies remain available.

### Edge Cases

Cover missing or stale data, partial transfers, insufficient storage, bad archive members, mismatched digests, no speech, denied permissions, route changes, repeated start, competing windows and cancellation while finishing. No silent network fallback. Show a localized recovery action while retaining the original draft and attachments.

## Requirements

### Functional Requirements

- **FR-001** Expose the same Voice Mode entry and shared preference in both iPad chat layouts. Only iPad Studio may create this provider. Preserve iPhone, visionOS, Android, desktop and game behavior.
- **FR-002** Link the reviewed native library at build time for iPad Studio. Keep executable code out of the Store model package. Exclude both the library and models from exported games and Ada Mirror.
- **FR-003** Fetch a versioned data-only ZIP using the existing Store client with a pinned asset ID and SHA-256 digest. Accept only the reviewed language pack, VAD and notices. No dynamic loading, extension installation or project file modification.
- **FR-004** Require microphone access for TinyASR. Request system speech recognition permission only on the Apple path. Never activate the microphone during downloads. Record only following a user action, with visible status, one take at a time.
- **FR-005** Stream bounded mono 16 kHz Float32 audio through the existing SpeechRecognitionProvider and SpeechRecognitionSession. Keep user audio and tentative text in memory. Do no network I/O during TinyASR recognition. Serialize finish, cancellation and ownership of native objects.
- **FR-006** Keep the existing Apple recognition service and speech output. Stop playback before starting capture. Commit the final transcript once to the initiating draft. Disable Send while listening or finishing. Make errors recoverable and preserve typed content.

### Key Entities

An iPad voice preference stores provider and TinyASR language. A model release identifies the Store item, compatible runtime, archive digest and exact contents. A take owns a capture generation, initial draft and recognizer session.

## Success Criteria

### Measurable Outcomes

- **SC-001** A fresh iPad Studio IPA starts without speech weights. Inspect the IPA and an Ada Mirror build and game export. Confirm their intended code and data boundaries.
- **SC-002** On a physical iPad, complete one install, cancel one download and reject corrupt, extra, oversized and executable files. Confirm offline reuse after relaunch and removal from settings.
- **SC-003** Exercise three languages in both layouts with network disabled. For each, confirm previews and one editable result. Check manual submission, switching, denial, interruptions and cancellation. Verify zero recorded audio files or speech requests in TinyASR mode.
- **SC-004** Verify Apple Speech still works after switching back. Test English and Russian UI, keyboard and VoiceOver, portrait and landscape, Split View, large text and at least 44-point touch targets. Run simulator layout checks and retain physical-device evidence.

## Assumptions

Defaulting to TinyASR displays its download action on first use. The download requires an explicit tap. Apple Speech is available immediately without the TinyASR data. TinyASR uses one approximately 36 MB download for all three languages. Download size is shown from the reviewed package. The library is part of the device build for Ada Studio, which may share an iOS binary across device families. The interface remains iPad-only. Any change to scope or automatic provider choice requires further review.

## AdaEngine Design

### Composer proposal

![Provider selection, model download and review on iPad](ipad-voice.png)

This rendered control detail uses MobileEditorVoicePanel, MobileEditorFont and the existing dark editor colors. Keep the current voice bubble, keyboard, close and submit actions. Use the existing menu style, stack fields at narrow widths, expose progress and retry to assistive technology, and restore focus after selection. The four crops show first use, transfer, preview and Apple Speech. Translate interface strings through Studio localization. System language is read-only on the Apple path.

### Ownership and compatibility

AdaAudio remains independent of Studio and TinyASR. The provider belongs to the editor. Adapt the existing AVAudioEngine tap using ordered conversion outside the audio callback. Use one session per take, copy the native event data immediately and release native state after pending work stops. Reuse the transcript semantics without a desktop process on iPad. Bridge the existing mobile voice session and shared composer without losing references or overwriting newer edits.

Produce a static XCFramework with device arm64 and simulator slices from pinned TinyASR sources in [TinyASR-Plugin](https://github.com/AdaEngine/TinyASR-Plugin). Use the upstream C API. Gate linking at the Studio SwiftPM build step that stages the IPA through Editor/project.yml. A shared iOS target condition alone would also affect Ada Mirror. Verify the staged binary and link map. Do not fetch code at runtime.

### Data and documentation

Distribute a separate Store item containing en-ru-uk.tzf, silero_vad.onnx and applicable licenses and notices. Verify a bounded download, regular-file inventory, hashes and extracted sizes before atomic installation in Application Support excluded from backup. Revalidate before use. Reject duplicate paths, links and unreviewed content. Store updates must match the pinned release. Retain Apache-2.0, MIT and corpus attribution with the models and in Studio notices.

Update [StudioAgentInterface.md](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioAgentInterface.md) and its [Studio Guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioGuide.md) entry. Demonstrate downloading, dictating “Add a bridge”, editing, switching back and deleting models. Distinguish Apple permissions from offline recognition and desktop ZIP installation. Regenerate and check the offline catalog, run the DocC guide checker and verify the example on iPad.
