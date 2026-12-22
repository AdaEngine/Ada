# Contract: Session wire format and shared rules

The messages, limits and relay behavior are those of [spec 015](../../015-editor-collaboration-sessions/spec.md) (protocol version 1). This feature adds no message and changes no field. The Swift implementation MUST accept and refuse the same bytes as `Editor/WebUI/src/collab/protocol.js`.

## Relay envelope

A packet is JSON `{ target, peerID?, payload }` over the relay WebSocket, with `payload` base64. The first frame after connecting is the `hello` control frame carrying the connection ticket. `CloudWebSocketTransport` already implements both. Create and join requests send `purpose: "editor"`; join also sends `joinCode`.

## Messages

Every JSON message has `v: 1` and a `type`. Chunks are the only binary frames: a byte `1`, a big-endian `UInt32` header length, the JSON header, then the file's own bytes. A chunk that is not binary, or a binary frame that is not a chunk, is invalid.

| type | direction | note |
| --- | --- | --- |
| `hello` | guest to host | name |
| `admit`, `decline`, `remove` | host to guest | `remove` may mean the session ended |
| `snapshot.begin`, `snapshot.chunk`, `snapshot.end` | host to guest | files with path, size, sha256, then chunks |
| `files.changed` | host to guests | removed paths; new bytes follow as chunks |
| `presence` | guest to host to guests | host forwards and sets the sender from the relay `source` |
| `roster` | host to guests | version, participants, colors |

## Rules shared by both implementations

1. **Frame size**: reject above 256 KiB before parsing.
2. **Path rule** (also the portable allow-list): at most 512 characters; only `[A-Za-z0-9_./-]`; no empty, `.` or `..` segment; and one of `.ada/project.json`, root `AGENTS|DESIGN|PLAN|PROGRESS|README.md`, `.ada/skills/<id>/SKILL.md` or `.md`, `Docs/**/*.md|txt`, `Tests/**/*.ada`, `Sources/**/*.ada`, `Assets/**` with an allowed extension (`png jpg jpeg wav ogg ascn tilemap tileset json ui glb gltf bin vox`).
3. **Native additions** (stricter, never looser): reject, on every platform, names that are reserved on Windows (`CON`, `NUL`, `COM1`...), segments ending in a dot or space, names that collide when case-folded, and any path whose resolved location leaves the session folder.
4. **Counts and sizes**: 512 files, 64 MiB total, 16 MiB per file, 512 removed paths; duplicates and chunk indexes out of range are invalid.
5. **Integrity**: every file's SHA-256 is verified before it is made visible. A mismatch ends the session with `invalidData`.
6. **Numbers**: presence numbers must be finite and within bounds; names are plain text up to 64 characters.
7. **Ordering**: the relay does not guarantee order. Snapshot assembly completes by chunk count; presence uses its sequence number; `roster` uses its version.
8. **Pacing** (host): all frames pass one token bucket of 512 KiB/s with a 192 KiB burst, and control messages go first. The relay disconnects a sender above 1 MiB/s.

## Shared test vectors

`Editor/Tests/Fixtures/SessionProtocol/vectors.json` holds accept and refuse cases for rules 1 to 7 (traversal, absolute and drive paths, reserved names, oversized values, bad checksums, truncated and re-ordered chunks, non-finite numbers, long and control-character names, malformed frames). A Node test (`Editor/WebUI/test/collab-vectors.test.mjs`) and a Swift Testing suite both read the same file, so the two implementations cannot drift unnoticed. Rule 3 cases are marked native-only.
