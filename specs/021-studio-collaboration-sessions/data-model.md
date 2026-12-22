# Data Model: Collaboration Sessions in Desktop Studio

Spec: [spec.md](spec.md). Wire values are defined by [015](../015-editor-collaboration-sessions/spec.md) and implemented for the browser in `Editor/WebUI/src/collab/protocol.js`. This document lists the native types and their rules; it adds no wire field.

## Session (one per running Studio, owned by `EditorSessionController`)

| Field | Meaning |
| --- | --- |
| role | `host` or `guest` |
| state | `idle`, `connecting`, `waiting` (guest, not admitted), `receiving`, `running`, `ended(reason)` |
| sessionID, peerID | from the relay's create/join response |
| code, expiresAt | join code and expiry (host only for the code) |
| participants | `[Participant]`, from the host's `roster` (version-ordered) |
| project | host: the open project; guest: the `SessionFolder` |

State transitions (guest): `idle -> connecting -> waiting -> receiving -> running -> ended`. A decline, removal, host loss, relay close, invalid data or the guest's own leave moves any state to `ended` with a reason. `ended` is terminal; a new join creates a new session.

State transitions (host): `idle -> connecting -> running -> ended`. Admission is per guest and does not change the host state.

`ended(reason)` is one of: `left`, `hostLeft`, `removed`, `declined`, `expired`, `full`, `connectionLost`, `invalidData`, `relayUnavailable`, `notSignedIn`, `diskFull`. Each reason has an English and Russian message (FR-015, FR-017).

## Participant

`id: UUID` (peer), `name` (plain text, at most 64 characters, control characters removed), `color` (one of the host-assigned palette values), `isHost`, `presence?`, `sceneHidden` (derived). Names are self-reported and never used for authorization.

## Presence

`scene` (portable path or empty), `camera { position, rotation, projection, orthographicScale }`, `selected` (entity identifier or none), `playing`, `sequence`. Numbers must be finite and within bounds; a sequence that is not newer than the stored one is dropped. Presence is held in memory only (FR-016).

## SnapshotFile and Snapshot (host)

`SnapshotFile`: `path` (portable relative path), `size`, `sha256`, bytes read once and hashed from those same bytes. `Snapshot`: `title`, `files`, `revision`. The host never sends a file whose bytes changed between hashing and sending; it re-reads and re-hashes instead.

Rules (FR-004, FR-005, FR-009):

- At most 512 files, 64 MiB in total, 16 MiB per file, 256 KiB per relay frame, file data in chunks of at most 96 KiB.
- A path is included only if the shared path rule accepts it (see [contracts/session-wire.md](contracts/session-wire.md)).
- `.ada/project.json` is rewritten before hashing: `ai`, `editor`, `run`, `runtime`, build targets, `paths.build`, `paths.generated` and run paths are cleared, exactly as the Playground's portable copy does.
- Scene files lose their `editor` state.
- Agent attachments, chat, provider settings, keys, build and generated output are never candidates.

## SessionFolder (guest)

A directory created by Studio for one session, with a marker file naming the session, the creating process and the creation time. It lives in an application-private location that no project list, index or sync feature reads, and it is removed on every end path and by a sweep at launch. Files are written only through the shared path rule and only inside this directory.

## Join link

`code` only. A link never carries a name, ticket, token or host identity.
