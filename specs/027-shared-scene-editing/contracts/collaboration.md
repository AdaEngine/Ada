# Session Editing Contract

## Capability and Ordering

The existing version 1 room envelope contains authenticated source and a targeted recipient. Editing extends its editor payload. Advertise capability with an optional integer `editing: 1` on `hello` and an equivalent confirmation on `admit`. A peer can use editing only with a confirming host and after receiving an initial authoritative state. An existing viewer continues using the saved project's snapshots.

Host edit results carry idempotent request IDs. Broadcast editing data only to admitted peers that negotiate editing. Prefer targeted sends through the existing pacer. A client with a gap in its accepted document stream asks for current authoritative state, including active leases, before accepting more local writes to affected documents.

## Lease Messages

Paths are case-collision-safe portable paths. File set, lengths, number of requests and frame size must be bounded. The host determines the peer from the inbound envelope, not from claims in edit payloads. An agent request ID is a printable UUID string.

| Type | Sender | Fields and behavior |
| --- | --- | --- |
| `edit.acquire` | Writer | `request`, `paths`. Enqueue or grant the complete declared set. |
| `edit.renew` | Writer | `request`, `generation`. Extend only the owner's still-active lease up to its fixed maximum hold time. |
| `edit.release` | Writer | `request` and optional `generation`. Without a generation cancel the request, including a grant that crossed the cancellation in transit. With the current generation release a held lease. |
| `edit.lease` | Host | `request`, `state` (`queued`, `granted`, `released` or `rejected`), optional `generation`, optional `reason`. Direct result to the submitting peer. |
| `edit.locks` | Host | `revision`, `leases` with `peer` and `paths`. Full lock projection, newer versions replace older projections. |

When an agent commits, one host validation checks ownership, generation, full transaction and base versions. The host publishes the accepted operation and releases the lease. No guest supplies expiry or runs a host command.

## Document Operations

Manual text editing uses anchored sequence operations. Agent text commits convert validated file changes into the same representation. Scene actions carry typed changes and observed state. In both cases each accepted update carries live document revision, identity, originating request and sufficient state for stable application across clients.

An editor enters read-only state on a valid lock projection until the host publishes release. Local changes preceding notification can be deferred and preserved. A manual resolution uses current write availability and a reviewed base. If the scene/property or text range is stale again, it remains a proposal and receives updated shared context.

## Text Synchronization Frames

A text participant sends an open request for an eligible path in the current portable inventory.
The host associates it with a stable live document ID and returns a chunked snapshot.

| Type | Sender | Fields |
| --- | --- | --- |
| `edit.text.open` | Editor | `path`, `request` |
| `edit.text.state` | Host | `path`, `request`, `document`, `revision`, `count` |
| `edit.text.chunk` | Host | `path`, `request`, zero-based `index`, `data` |
| `edit.text.submit` | Editor | `path`, `document`, `operation`, optional reviewed `base` and optional `lease` |
| `edit.text.accepted` | Host | `path`, `document`, `revision`, `operation`, authenticated `author` |
| `edit.text.rejected` | Host | `path`, `document`, operation ID, machine-readable `reason` |
| `edit.text.unavailable` | Host | `path`, `request` |
| `edit.text.cursor` | Editor and host | `path`, `document`, `sequence`, `caret`. The host supplies authenticated `from`. |

Concatenating the data strings by index produces a JSON object with `baseline` and `entries`.
Entries carry an operation and its author. Each chunk has at most 20 Ki UTF-16 code units and
ends at a scalar boundary. Baseline anchors begin with `base:`. Inserted runs use the
operation UUID and insertion ordinal followed by the scalar offset. Wire peer UUIDs and
operation IDs compare in canonical lowercase. Native and browser model tests exercise the
same operation shape. Host admission, completion of initial project transfer and opening the
individual file are required before document operations.

Typing omits a base so disjoint changes can combine. A reviewed resolution or agent write supplies
the exact reviewed base revision, which the host rechecks before applying it. Agent writes also
require `lease.request` and `lease.generation`. A limit violation never advances the accepted clock
or revision. A stale reviewed edit remains available to its author.

Cursor messages are ephemeral and paired with the file identity. A caret contains `anchor` and
`head` references to sequence elements, with null for the start of the document. A null caret
clears presence. The host forwards to negotiated viewers of the same file. The browser sends
changes at most once per 67 ms. A receiver can ignore cursor frames while continuing text sync.

## Scene Synchronization

The browser clients additionally exchange optional `scenes: 1` on `hello` and `admit`.
The capability requires text editing negotiation. A scene editor opens a published scene
with `edit.scene.open`. The host supplies its document identity, revision and chunked
scene state. A subsequent `edit.scene.submit` supplies the transaction request, document
identity, base revision, and affected entity or field paths with their before and after
values. An explicitly reviewed resolution uses `review: true`, which requires the host
to match the reviewed base revision exactly. Publishing removal of an existing document
clears the document cache and retires intersecting leases and queued requests. Publishing
a file at that path later creates a fresh live document identity when a participant opens it.
