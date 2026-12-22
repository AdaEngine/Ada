# Feature Specification: Editor Collaboration Sessions

**Feature Branch**: `codex/editor-collaboration-sessions` (proposed)

**Created**: 2026-12-08

**Status**: Draft

**Input**: Work on one project together from Playground and Studio. See the other person's camera fly through the scene, and later edit without overwriting each other. Do not store a copy of the other person's project in Ada Cloud.

**Visual proposal**: [proposal.png](proposal.png) (source: [proposal.html](proposal.html)).

## Scope of this release

A **session** connects a host, who owns the open project, with up to seven guests. This release delivers joining by code, a temporary read-only copy of the host's project for each guest, and live camera and selection presence. Guests cannot change the project yet.

Later releases, outside this specification: synchronized scene editing with per-user Undo, then script and asset editing.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Watch each other in Playground (Priority: P1)

A creator opens a project in Playground, chooses **Share session** and sends the code to a friend. The friend enters the code, signs in if needed and waits. The creator admits them. The friend's editor opens the same scene, and each sees the other's editor camera move, with a name label.

**Independent test.** Two accounts in two browser profiles. Admit the guest, fly the camera on each side and confirm the other side follows. Move an object as host and confirm the guest sees it.

1. **Given** an open project, **when** the host starts a session, **then** a join code is shown and the project is not sent anywhere until a guest is admitted.
2. **Given** a signed-in guest who entered a valid code, **when** the host admits them, **then** the guest receives the project, with transfer progress, and opens it read-only.
3. **Given** a pending guest, **when** the host declines, **then** the guest receives no project files and sees that the request was declined.
4. **Given** two participants in the same scene, **when** one flies the camera, **then** the other sees the camera body, view direction and name move smoothly.
5. **Given** a remote participant, **when** the viewer chooses **Follow**, **then** the viewer's camera tracks theirs until the viewer moves their own camera or chooses **Stop following**.
6. **Given** a running session, **when** the host edits and the change is saved, **then** guests see the updated scene without losing their camera.

### User Story 2 - Host a session from Studio (Priority: P2)

A creator working in desktop Studio on a local AdaScript project shares a session. A Playground guest joins and watches. Nothing is uploaded to Ada Cloud storage.

**Independent test.** Host a local AdaScript project in Studio, join from Playground, and confirm both cameras are visible on both sides.

1. **Given** a local AdaScript project, **when** the host shares and admits a guest, **then** only the portable project file set is sent.
2. **Given** a project that is not portable AdaScript, or exceeds the limits, **when** the host tries to share, **then** Studio explains why before creating a session.

### User Story 3 - Join from Studio (Priority: P3)

A guest joins from desktop Studio. The project opens from a temporary session folder that is removed when the guest leaves.

1. **Given** a received project, **when** it opens in Studio, **then** no project script, build command, terminal command or agent runs without an explicit action by the guest.
2. **Given** the session ends or Studio restarts, **then** the temporary folder is deleted.

### Edge Cases

- The host closes the editor or loses the connection for more than 10 seconds: the session ends and guests see why. A guest's temporary copy is discarded.
- A guest reconnects: the relay issues a new ticket only through a new join, and the host admits them again.
- The session reaches its 2 hour limit or 8 participants: show a specific message.
- The host switches to another project: the session ends.
- A participant is in a different scene: their camera is hidden in the viewport and the participant list shows which scene they are in.
- A participant is in Play: their editor camera freezes and is marked **Playing**.
- A WebGPU-less browser cannot show cameras; the participant list still works.
- A second tab of the same account joins as a separate participant.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The host MUST be able to start and end a session; ending it disconnects all guests.
- **FR-002**: Create and join MUST declare `purpose: "editor"`; joining MUST require a signed-in account.
- **FR-003**: The host MUST admit each guest before any project data is sent, and MUST be able to remove a guest.
- **FR-004**: The host MUST send only the portable project file set. Chat history, AI provider settings, keys, `editor`/`run` metadata and the scene file's editor state MUST NOT be sent.
- **FR-005**: Ada Cloud MUST NOT persist session payloads or create a workspace for a guest.
- **FR-006**: A guest MUST be read-only: no cloud save, no browser recovery draft, no conflict copy, no publication, no AI edits, no ZIP export.
- **FR-007**: Host changes MUST reach guests as changed and removed files after the host's save.
- **FR-008**: Presence MUST carry scene path, camera position, rotation, projection, orthographic scale, selected entity and play state.
- **FR-009**: Presence MUST be sent only on change, at most 15 times per second, and MUST NOT be stored.
- **FR-010**: A new participant MUST immediately receive the latest presence of everyone.
- **FR-011**: Received data MUST be validated: size and count limits, portable paths, finite numbers, names as plain text of at most 64 characters.
- **FR-012**: All new text MUST exist in English and Russian.

### Key Entities

- **Session**: join code, host peer, expiry, participants.
- **Participant**: peer ID, self-reported display name, color, role, latest presence.
- **Session snapshot**: the portable files currently shared, each with size and SHA-256.

## Design

### Ownership and transport

The existing Multiplayer relay carries the session. It is host-authoritative: guests send only to the host, and the host forwards presence to the other guests, setting the sender from the relay's `source` field. The relay reads only the routing envelope.

Playground uses a browser `WebSocket`. Studio uses `CloudWebSocketTransport` from `AdaMultiplayer`.

Relay change (Ada Cloud): a room has a purpose, `game` (default, unchanged behavior) or `editor`. A code only joins a room of the requested purpose.

### Messages

JSON inside the relay payload, each with `v: 1` and `type`:

| type | direction | content |
| --- | --- | --- |
| `hello` | guest → host | display name |
| `admit`, `decline`, `remove` | host → guest | reason where applicable |
| `snapshot.begin` | host → guest | title, files with path, size, SHA-256 |
| `snapshot.chunk` | host → guest | path, index, base64 data |
| `snapshot.end` | host → guest | revision counter |
| `files.changed` | host → guests | removed paths; new content follows as chunks |
| `presence` | guest → host → guests | FR-008 fields |
| `roster` | host → guests | participants, names, colors |

Camera values are the engine `Transform` of the editor camera, so Playground and Studio share one convention.

### Limits

Relay defaults: 256 KiB per frame, 1 MiB/s per sender, 8 participants, 2 hours. File data is split into chunks of at most 96 KiB before encoding and paced to at most 768 KiB/s of frames, leaving room for presence. Project limits are the workspace limits: 512 files, 64 MiB, 16 MiB per file.

### Trust

The join code is not enough to receive source: the guest signs in and the host admits them. The display name is chosen by the guest and is not proof of identity; the admission prompt says so. A guest's editor treats received files as untrusted. Playground renders them in the existing isolated preview origin.

### Alternatives considered

- **Shared cloud workspace with a server operation log.** Works while the owner is offline, but stores the project and needs membership and server-side sequencing. Rejected: projects should not be duplicated into Ada Cloud.
- **Peer-to-peer (WebRTC).** Removes relay traffic but needs signalling and TURN, and a second transport for Studio. Not justified at this size.
- **CRDT for scenes.** Unnecessary while one host orders changes.

### Platform impact

Playground (browser) and desktop Studio. Mobile Studio is out of scope. The production Cloud edge currently answers 404 for `/v1/multiplayer/*`; enabling sessions in production is a separate deployment decision.

## Success Criteria *(mandatory)*

- **SC-001**: A guest sees a 20 MiB project open within 60 seconds of admission on a normal connection.
- **SC-002**: Remote camera movement appears within 300 ms on the same continent and does not visibly jump during continuous flight.
- **SC-003**: After a session, Ada Cloud storage holds no new object or workspace record for any guest.
- **SC-004**: Presence from seven guests does not lower the editor's frame rate by more than 5%.

## User Documentation

A "Work together" article in the Studio Web guide (`Editor/Documentation/StudioWeb.md`) and the editor guide (`Editor/Documentation/EditorGuide.md`): sharing, admitting, following, what is and is not sent. Offline documentation is regenerated with the existing script.

## Assumptions

- Any signed-in account can host or join; no Cloud Pro requirement.
- The host stays online for the whole session.

## Open decisions for review

1. Should hosting require Cloud Pro? Default in this draft: no.
2. Should the host be asked to admit each guest (FR-003)? Default in this draft: yes.
