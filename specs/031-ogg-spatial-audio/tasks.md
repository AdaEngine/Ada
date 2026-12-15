# Tasks for Ogg Vorbis and per-source spatial audio

## US1 — Decode and export Ogg
- [x] T001 Add a generated Vorbis fixture and measure actual miniaudio file and memory output through AudioPlaybackTests. Verify invalid input and existing WAV behavior (FR-001, FR-006, SC-001).
- [x] T002 Enable the pinned decoder in both miniaudio wrappers and register the AdaAudio extension (FR-001, FR-006).
- [x] T003 Add the Web Player manifest regression and enable Ogg packaging. Build and play a packaged scene in the browser (FR-001, SC-001).

## US2 and US3 — Source and listener controls
- [x] T004 Add scene serialization, runtime, PCM and AdaScript tests for the default and explicit opt-out. Check relative gain, orientation, first buffer, independent playback and live updates (FR-002 through FR-005, SC-002 through SC-004).
- [x] T005 Implement mode control, initial playback configuration and listener/source pose updates in AdaAudio. Preserve explicitly non-spatial callers (FR-002 through FR-005).
- [x] T006 Preserve the setting through Studio scene materialization, refresh the generated Web agent contract, and cover decoding with the existing descriptor test (FR-003).

## Delivery
- [x] T007 Update the audio guide and DocC navigation. Verify examples, DocC, and supported platform evidence.
- [ ] T008 Run convergence, current runner validation and independent review. Resolve findings and verify Done evidence.
