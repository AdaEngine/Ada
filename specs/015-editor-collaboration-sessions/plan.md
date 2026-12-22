# Implementation Plan: Editor Collaboration Sessions

**Spec**: [spec.md](spec.md) · **Date**: 2026-12-08

## Summary

Deliver the spec in three increments that match its user stories. This plan covers **increment 1 (US1, Playground ↔ Playground)**. US2 and US3 (Studio) get their own tasks after increment 1 is accepted.

## Technical context

- JavaScript (ES modules, React 18) in `Editor/WebUI`; tests with `node --test`.
- Player runtime JavaScript in `Plugins/AdaWebExportPlugin/Runtime`; no Swift or WASM ABI change. The existing `camera` editor command already reads and writes the editor camera.
- Ada Cloud Multiplayer relay (separate repository) with the `editor` room purpose.
- No storage anywhere: no workspace record, no browser recovery draft for guests.

## Structure

| File | Responsibility |
| --- | --- |
| `Editor/WebUI/src/collab/protocol.js` | Message validation, limits, chunking, snapshot assembly |
| `Editor/WebUI/src/collab/relay.js` | Relay WebSocket envelope and paced send queue |
| `Editor/WebUI/src/collab/session.js` | Host and guest state machines, independent of the DOM |
| `Editor/WebUI/src/collab/controller.js` | Binding to Studio: API calls, guest document, presence, follow |
| `Editor/WebUI/src/ui/session.jsx`, `src/session.css` | Panel, join dialog, follow banner |
| `Plugins/AdaWebExportPlugin/Runtime/studio-peers.js` | Remote camera overlay with interpolation |

Existing files receive small hooks only, because the checkout has unrelated uncommitted work in them.

## Rules that follow from the relay

- `allPeers` reaches every connected socket, including guests who are not admitted. The host therefore only addresses single admitted peers.
- The relay does not guarantee frame order. Snapshot assembly completes by chunk count, and presence carries a sequence number.
- A sender above 1 MiB/s is disconnected. Every frame passes one token bucket (512 KiB/s, 192 KiB burst); file chunks travel as raw bytes, not base64 inside JSON. Editor rooms measure the limit over four seconds, so a stalled network that delivers at once does not disconnect the host.
- Relay fixes required in Ada Cloud: a frame for a departed peer must not close the host, and frame accounting must not overwrite a concurrent join.

## Verification

- Unit tests for protocol, relay envelope and session behavior with an in-memory relay.
- Player overlay tests with the existing DOM test environment.
- Two browser participants against a local harness (mock Cloud API and relay) with a real exported Player.
- Ada Cloud: core tests and a Linux build of `MultiplayerRelay`.

## User documentation

"Work together" section in `Editor/Documentation/StudioWeb.md`.
