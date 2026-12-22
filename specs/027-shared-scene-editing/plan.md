# Implementation Plan: Collaborative Editing for People and Agents

**Branch**: `codex/shared-session-editing` | **Date**: 2026-12-13 | **Spec**: [approved revision](spec.md)

## Summary

Extend the existing host-authoritative editor session with live collaborative text, semantic scene actions and bounded agent write leases. Continue to route the saved project to viewer-only clients. Use one wire contract and conformance fixtures on native Studio and Playground.

## Technical Context

- Swift 6.2 language mode in the AdaEditor package, and JavaScript with React and CodeMirror in Editor/WebUI. Use the existing AdaUI text view and CodeMirror change transactions.
- The room host orders operations, owns live document state and performs normal workspace persistence. The relay forwards bounded payloads using authenticated peer IDs. Guest workspaces remain temporary.
- Support Windows and macOS desktop Studio and Playground in both hosting directions. Use Swift Testing, Node tests, a local relay and real editor instances. Preserve the existing eight-peer and portable-project constraints.
- Buffer local typing without a network round trip. Send operations rather than serializing the entire file on each keypress. Test disconnection, replay, Unicode and repeated writes at the transition into and out of a lease.

## Constitution Check

The user approved revision `2e84b1316f7b3ff13bb571847d929dd40a00d27c5e9ca0be34dd50e9a5821b22` in the project conversation. The approved visual covers the workbench, Agent panel, text recovery and scene conflicts. Code changes follow Red, Green and Refactor, with affected platforms and independent review recorded through the contribution runner. The existing transport, document codecs and normal file save boundaries remain the owning paths.

## Project Structure

- `Editor/Sources/AdaEditor/Session/` and `Editor/WebUI/src/collab/` own wire negotiation, lease ordering, live document revisions, guest state and replay.
- The native workbench, AdaUI text editing path and `Editor/WebUI/src/ui/source-editor.jsx` map the existing editing, Undo and presence actions to collaborative operations.
- Native built-in Ada AI and `Editor/WebUI/src/agent-tools.js` route approved writes through the same authority and report queue state. Direct filesystem and shell writes from unrelated tools are external changes.
- Native and web scene command paths reuse existing validation and storage. Scene edits share the file lease and apply inverses at semantic boundaries.
- `Editor/Tests/AdaEditorTests/`, `Editor/Tests/Fixtures/SessionProtocol/` and `Editor/WebUI/test/` cover the portable wire and production session paths. UI evidence covers both mixed-client hosting directions.

## Implementation and Delivery

First implement and test the lease authority and negotiated routing on both hosts. Add host-owned live buffers and real text editing entry points. Integrate both agents, deferred editing and recovery at the text boundary. Connect semantic scene operations and safe Undo. Keep editing inactive for a peer until initial synchronization completes. Test every ordinary authoring entry point that can bypass the mutation path.

Update **Work together** in `Editor/Documentation/EditorGuide.md` and `Editor/Documentation/StudioWeb.md`. Regenerate the offline catalog at `Editor/Sources/AdaEditor/Assets/Documentation/catalog.json`, with applicable translations. Follow the [quickstart](quickstart.md) in both hosting directions. Run docs, offline catalog and localization validation and record the rendered native and browser states before independent review.

## Design References

[Research](research.md) · [Data model](data-model.md) · [Session contract](contracts/collaboration.md) · [Validation walkthrough](quickstart.md)
