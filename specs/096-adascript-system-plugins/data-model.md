# Service ownership and validation

| Entity.field | Constraint | Relationships and transitions |
| --- | --- | --- |
| Revision.entry | One tool API 5 source with matching ID, permissions and declared panel or service. Version 3 sources or verified protocol 5 files only. | Discover → inspect → install. No code executes. Conflicts disable activation. |
| Revision.resources | Unique slots with relative names. Explicit file access, endpoint, transport direction, program arguments, speech languages or native signatures. | Immutable after inspection. Reject unspecified resources, extra files and unsupported platforms. |
| Grant.identity | Machine-local project identity, revision digest and effective bindings, including executable content identity and signed publisher. | Pending → enabled → revoked or suspended. Recheck before consent, activation and use. No implicit renewal. |
| Session.generation | A distinct identity per activation. One restricted VM and private resource table. | Activate → running → retiring → disposed. Invalidate deliveries first, then terminate and drain outstanding work. |
| Job.ticket | Opaque reference owned by one session with operation, slot, deadline and quota. | Staged → started → ordered data or progress → single terminal outcome. Throw away staged work on callback failure. Retired sessions receive nothing. |
| Data.value | UTF-8 text, byte sequence or bounded JSON. Preserve signed 64-bit integers. Reject non-finite numbers, cycles, handles and engine objects in JSON. | Copy data across the VM boundary. Slice with checked ranges. Never log payloads. |
| Reference.owner | Helper instance, library, pointer type, validity, ownership, destructor, optional extent and write permission. | Live → released or invalid. Views share owner lifetime. Explicit release and normal cleanup are serialized. Crash invalidates the whole helper generation. |
| Take.provider | Explicit reviewed release and language. Single active capture bound to a draft revision. | Starting → ready → recording → finishing → inserted once or discarded. Consent loss, focus changes or draft changes discard late text. |
