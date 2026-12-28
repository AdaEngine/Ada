# Implementation Plan: Mobile Studio workspace

**Branch**: `codex/mobile-studio-workspace` | **Date**: 2026-12-28 | **Spec**: [Approved design](spec.md)

## Summary

Give the existing phone editor a scene-first route. Reuse its project library, scene workbench, assistant and runtime. Keep navigation controls close to the active pane. The approved visual references are in [visuals](visuals).

## Technical Context

Swift 6.2 language mode, SwiftPM Editor package, AdaUI, iOS and Android mobile shell including Duo and the iPad Mobile Agent. Use existing file formats and project UUIDs. Keep rendering, document edits and runtime commands on their existing actor. Avoid disk scans in view bodies and preserve one editing context per open document. Keep the currently running session stable across geometry updates.

## Constitution Check

The user approved revision `3f6e34fa43aa` after reviewing the updated bottom row. Approval is registered. Production changes follow the Code gate, focused Red/Green/Refactor, scoped validation and independent Ada review. The mobile redesign stays in existing modules. No new dependencies or architectural decisions are required.

## Project Structure

### Documentation (this feature)

The [research](research.md), [model](data-model.md), [navigation contract](contracts/navigation.md) and [walkthrough](quickstart.md) cover the three journeys. Add the user guide in `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioMobileWorkspace.md`, link it in `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md` and `Articles/Studio/StudioGuide.md`, refresh the offline catalog, record the new Duo decision and update the mobile agent guide.

### Source Code (repository root)

- FR-001/002. Separate initial project scaffolding from opening in `Editor/Sources/AdaEditor/UI/Mobile/`. Use the real configured entry and project-scoped paths. Search titles without altering persisted order. Show the most recently opened project first, including backward-compatible index decoding.
- FR-003/004. Host the editor session across workspace destinations. Reuse workbench selection, history, change and save handlers. Route scene files into the session, keep scripts and assets on the file cover. Gate Play on a successful save, reuse existing playtest simulation and feedback.
- FR-005/006/008. Compose the viewport and contextual controls from available space and active divisions. Render bottom buttons with localized hold help, side controls with the existing automatic glass style, and black mobile theme roles. Use real navigation and controls in the shared shell and localize both languages.
- FR-007. Retain the agent, provider, attachment and permission owners and cancellation paths. Never inherit another project's scene or draft.

## Complexity Tracking

Use a mobile session for each workspace and separate authoring and preview lifetimes. Prefer the existing split-frame and tab presentations. A real device rotation can change both shape and size class.

## AdaEngine Validation

Run Swift Testing in `Editor/Tests/AdaEditorTests/` for project opening, library order, layout and editing. Verify actual saved files and undo. Check mobile simulator builds through bq and use the Android build queue for Android. Capture the walkthrough in English and Russian at compact widths, both landscapes, Duo poses and keyboard transitions. Exercise taps, long press, pointer exit, focus, disabled controls, error and empty states. Check localization, DocC, offline navigation and the real sample walkthrough. Run contribution preflight, Review, convergence, independent review and Done, reporting blockers explicitly.
