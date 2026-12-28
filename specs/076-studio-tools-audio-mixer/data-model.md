# Studio Tools Data Model

- **Mixer configuration** is a versioned project asset with a permanent Master identifier. Other bus identifiers survive rename. Each bus has one valid parent, finite gain, a mute flag and an optional bounded low-pass setting. The parent relation is acyclic. Removing a bus with references requires the editor transaction to resolve those references.
- **Snapshot** contains a stable identity, display name and settings keyed by bus identifier. A transition duration is finite and nonnegative. It does not carry routing or player category gain.
- **Source** persists an optional bus identifier, positive finite pitch scale and a bounded nonnegative percentage spread. Missing settings default to Master, unity pitch and zero variation. A fresh play samples variation once.
- **Workspace selection** remembers the last Tools tab. Inspector or viewport state stays with the current document. Leaving active terrain interaction cancels any in-progress stroke.
- **Agent target** is a project asset path or scene and stable entity identity. Mutations check the relevant expected revision, validate inputs before commit, and return a result that describes the changed state or diagnostics.
