# Implementation Plan · Cinematic Movie Maker

**Work item** 040-cinematic-movie-maker | **Date** 2026-12-16 | [Approved specification](spec.md)

## Summary

Extend the scene Animator with a saved cinematic sequence and a camera preview. Share sequence evaluation, project profiles, recording and encoding between Studio and desktop automation. Keep direct legacy Movie Maker capture available.

## Technical Context

Swift 6.2 language mode and SwiftPM, with the pinned native toolchains. Use AdaUI, the SAGA renderer, the existing offline audio mixer, and FFmpeg/ffprobe as local optional executables for encoded profiles. Scene and project data remain local and versioned. Native Windows, macOS and Linux are delivery targets. Engine code still builds where its existing PNG/WAV path is available. The capture loop retains bounded memory. Job state and scene runtime stay main-actor isolated. Sequence and file outputs are protected from stale revision writes and accidental destination reuse.

## Constitution Check

Approval is bound to the exact specification and visual shown to the contributor. Use real project, filesystem, camera and encoder behavior in tests. No production changes outside the registered feature scope. Deliver discoverable user guidance and actual platform evidence to independent review.

## Project Structure

- Engine audio timing and PNG/WAV writer in Sources/AdaEngine/MovieMaker.
- Scene sequence, playback and editor job model in Editor/Sources/AdaEditor.
- Shared AdaUI Animator, toolbar and project settings in Editor/Sources/AdaEditor/UI/Editor.
- Project settings persistence uses AdaProjectEditor. Desktop CLI and MCP call the editor movie service.
- Swift Testing in the nearest root and editor test targets. User workflow in StudioMovieMaker, MovieMakerGuide and StudioCLI.

See [research](research.md), [data model](data-model.md), [automation contract](contracts/automation.md) and [fixture](quickstart.md).

## AdaEngine Validation

Run MovieMakerTests for fractional sample alignment and existing capture behavior. Run CinematicSequenceTests and encoder integration through AdaEditorTests. Validate playback, render start/status/cancel, stale writes and collision handling on a temporary project. Use a staged distribution to verify toolbar controls, settings, camera cuts and audio, then probe both video outputs and a short 4K/180 PNG/WAV take. Record measured readback, file write, and encoding stages where available. Run documentation checks and independent review. Unsupported hosts and tools remain explicit blockers.
