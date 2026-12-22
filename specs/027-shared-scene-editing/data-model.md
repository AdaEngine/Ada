# Collaboration Data Model

## SharedDocument

- **identity**. Stable across a rename, new on recreation of a deleted path.
- **path**. Validated portable project-relative path.
- **revision**. Monotonic accepted live revision independent of saved file snapshots.
- **kind**. Editable text or structured scene.
- **content**. Accepted text sequence or validated scene. The host has the replica that enters project persistence.

## TextOperation

- **operation identity**. Unique within a session and used to deduplicate delivery.
- **stable anchors**. Shared sequence elements identify locations independently of platform string offsets.
- **insertions and deletions**. Valid whole Unicode scalar sequences. An insertion can contain a contiguous run, and concurrent runs have deterministic ordering.
- **author and history group**. Transport identity identifies the peer. History preserves each author's undo granularity.

## SceneAction

- **target identity**. One or more existing entity IDs or proposed fresh entity IDs.
- **observed properties and dependencies**. Used to check stale overlaps, structural references and safety of inverses.
- **operations**. Validated atomic mutation group.

## WriteLease

- **request**. Unique request ID paired with the transport-authenticated peer.
- **paths**. Distinct portable paths naming the current shared files or a reservation for creation. Structural changes check both the file and path. A request changes state from queued to granted, released or rejected.
- **generation**. A host-assigned monotonic integer, required on write, renewal and release after a grant.
- **expiry**. Host-clock renewable deadline with hard limit. Removing a peer cancels its requests and expires its leases.
- **waiting order**. Overlapping requests wait behind older live requests. Unrelated paths can proceed. A grant covers the whole set.

## PendingEdit

- **base**. Observed state before the relevant shared change.
- **proposal**. Locally retained intent. If it cannot safely apply, the author can explicitly revise it against current shared content.
