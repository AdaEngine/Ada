# Feature Specification: Collaborative Editing for People and Agents

**Feature Branch**: `codex/shared-session-editing`

**Created**: 2026-12-13

**Status**: Draft

**Input**: Let every admitted participant work in the shared project. People type and see each other's edits in real time. An agent takes a temporary write lease on the files it is changing, and agents that need the same files wait their turn.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Write together in one document (Priority: P1)

Two people open the same AdaScript file, type in it simultaneously and see both edits in the shared editor. Each person keeps their own caret, selection, scroll position and Undo history.

**Why this priority**: A team can work in the same project and same file without handing over control.

**Independent Test**: Host a session in desktop Studio and join it in Playground. Open the same source file, delay network deliveries, type at different positions and then at the same insertion point. Give each person a different string and run Undo on one side.

**Acceptance Scenarios**

1. Given both people can edit a shared text file, when both type before receiving the other's edit, then their own input appears immediately and all clients converge on one result that incorporates both insertions.
2. Given a teammate deletes or inserts text while another person types, when both operations reach the document, then neither is applied to an unrelated position and everyone's caret remains attached to their own work.
3. Given two people have made edits, when one person chooses Undo or Redo, then the command affects their own operation while preserving the other person's contribution.
4. Given an admitted editor creates, renames or deletes an eligible file, when the action is accepted, then everyone sees the updated file tree and edits meant for an older file identity never reach a replacement file at the same path.

### User Story 2 - Keep working while an agent changes a file (Priority: P1)

Mia is editing `Player.ada` by hand. Alex asks an agent to edit it. The agent can start even though Mia has it open. During that agent write, Mia can read the file and edit the rest of the project. A second agent that needs `Player.ada` waits. Agents that need different files keep working.

**Why this priority**: Agents can work with the team without clobbering one another or blocking the project.

**Independent Test**: With two participants, open `Player.ada` and `Level.ada`. Start two agent requests for `Player.ada` and one for `Level.ada`. Observe status in the editor and Agent panel. Complete one run and cancel another. Repeat with the first agent disconnected before it can finish.

**Acceptance Scenarios**

1. Given a person has a file open or is actively typing, when an agent requests the file for a write, then the host can grant the lease and the agent works from the latest accepted text, including manual edits accepted before the lease.
2. Given an agent holds the file's write lease, when a person tries to change it through the editor, paste, Undo, format or another editor command, then the file stays readable and their other files remain editable. The file names the participant whose agent holds it.
3. Given a second agent requests a leased file, when the first agent commits, cancels, fails or loses its lease, then the waiting request can proceed in order, reads the current document, and rechecks its planned change before writing. A request for a separate file can proceed immediately.
4. Given an agent needs several files in one validated action, when one of the files is leased, then the action waits without holding a subset. Cancellation or an expired lease cannot leave a partial edit or block subsequent writers.
5. Given the file is released with no other agent owning it, when the person returns to typing, then the same tab is editable again and their caret and selection are restored as far as the updated text permits.

### User Story 3 - Recover a change at the handoff (Priority: P1)

A local keystroke or an agent's prepared edit can overlap a version change before it reaches the host. The editor incorporates changes whose intent is clear. If the same text was independently replaced and the editor cannot safely combine the results, it shows the shared text alongside the proposed text and lets the author review a resolution.

**Why this priority**: A team needs a predictable handoff without losing work typed during a lock transition.

**Independent Test**: Delay a manual edit that was produced just before a lease notification. Commit an agent edit to a different region and verify automatic integration after release. Repeat with an overlapping replacement and verify that both versions are available for recovery. Change the shared text again while the recovery panel is open.

**Acceptance Scenarios**

1. Given typed text is pending when the lease arrives, when the agent releases the file, then the editor incorporates a compatible pending edit automatically. If it overlaps an incompatible change, the author can inspect the pending text and keep the shared text or apply a reviewed resolution.
2. Given an agent prepared an edit from an earlier revision, when it obtains the lease, then it rereads the current document and adjusts its edit before committing. An incompatible change that cannot be resolved is surfaced to the requester with the proposed edit retained and the lease released.
3. Given the affected shared text changes during review or the file is leased again, when the author tries to apply a resolution, then the editor refreshes the comparison or waits for access, preserves the resolution draft, and leaves shared content intact until the edit can apply safely.
4. Given a participant disconnects before receiving confirmation, when they return through fresh admission, then the editor separates accepted work from pending local work and does not publish an older copy of the file.

### User Story 4 - Edit a scene together (Priority: P2)

Every admitted editor can use the scene hierarchy, viewport and inspector to work on the same scene. People can edit different properties of one entity simultaneously. The same agent write lease applies to a scene file while an agent edits it.

**Why this priority**: Collaboration continues to cover the 2D and 3D scene work that motivated this change.

**Independent Test**: With Studio and Playground in a mixed session, have one person move an entity while the other renames it. Next compete on the same transform field, undo an unrelated edit, and ask an agent to change that scene while the other participant inspects it.

**Acceptance Scenarios**

1. Given both people can edit the scene, when they change different properties of the same entity, then both edits are accepted and every client still has its own camera and selection.
2. Given both people change the same property from the same starting state, when one edit is accepted first, then the other person sees the current and proposed values with **Use shared value** and **Apply mine**. Any explicit retry checks the property version displayed in the prompt.
3. Given a compound scene action depends on an entity or subtree changed by a teammate, when the stale action would overwrite or remove that work, then the full action is rejected and the shared scene remains intact.
4. Given one person chooses Undo or Redo, when the inverse is safe, then it preserves teammates' work. When an inverse would undo a teammate's change, the editor explains the conflict.
5. Given an agent is committing to a scene file, when a person inspects that scene, then they can still navigate and select entities. Mutation commands return to normal when the lease ends.

### Edge Cases

- A session update arrives out of order or more than once. Clients apply it once or resynchronize to the correct current document.
- A manual insertion, Unicode composition, completion or formatting action is in flight when the lease begins. The editor preserves pending local input and indicates whether it has been published, deferred or needs review.
- A lease holder disconnects, misses renewal, stops a run or leaves. The host expires or releases the lease and refuses late writes from the old holder. An affected file becomes editable or passes to the next valid request.
- A queued request is canceled, exceeds its wait deadline or targets a deleted file. It leaves the queue without acquiring write access. Recreating the same path does not revive related requests or stale edits.
- A host file changes on disk or persistence fails. The host follows the existing recovery path, keeps accepted in-memory edits and surfaces the conflict. An older saved snapshot cannot overwrite live accepted state.
- A new client joins an older host, or an older client joins a new host. The mutually supported viewer path remains available and explains the view-only state.
- If the host ends the session while work is pending, accepted edits stay in the host workspace and pending work is identified to its author. A guest can recover the pending text without publishing a copy of the shared project.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001** Every admitted participant using an editing-capable desktop Studio or Playground client MUST be able to edit shared text and scenes after initial sync. The admission prompt MUST state that supported clients can edit and use built-in agent editing. The same arbitration MUST apply to the host and guests.
- **FR-002** Manual editing MUST publish fine-grained text operations and converge deterministically for concurrent insertions, deletions and replacements. Local typing MUST appear without waiting for a network round trip. The editor MUST preserve each user's Undo, selection and viewport, and show other participants' text carets in the same file with their identity.
- **FR-003** Admitted editors MUST be able to create, rename and delete supported shared text files through the normal project navigator. File identity MUST survive rename and must distinguish a deleted file from a replacement at the same path. Structural changes affecting an actively leased file MUST obey its lease.
- **FR-004** Every built-in agent write to shared source or a scene, including create, replace, patch and semantic scene operations, MUST obtain write access from the host. A lease belongs to one participant's agent run and covers only the declared affected files or reserved creation paths. An open tab or active human typing MUST NOT hold a lease or block an agent request.
- **FR-005** While an agent holds a lease, other participants and their agents MUST be able to read the accepted contents. Humans MUST be blocked from mutating those files once the lease takes effect, with a visible owner and a clear read-only state. Competing agent write requests MUST queue in order for overlapping files. Disjoint requests and manual edits to other files MUST proceed independently.
- **FR-006** Grants and commits of a declared multi-file action MUST be all or nothing within the live session. Each lease MUST have expiry, a maximum total hold time and cancellation. The agent MUST release it on completion, failure or cancellation, and the host MUST recover it on disconnect or expiry. Once its maximum hold time is reached, the same writer MUST join the back of the queue for another lease.
- **FR-007** The host MUST establish an ordered transition between manual editing and the lease. Manual edits accepted before the transition MUST be included in the agent's base. Pending local text from before the client's lock notification MUST be preserved and automatically integrated after release when safe. The host MUST reject stale or unleased agent writes, and the same submission MUST apply at most once.
- **FR-008** Conflict recovery MUST show the current shared content and the proposed change on the affected document. The author MUST be able to keep the shared version or apply an explicitly reviewed resolution. Applying a resolution MUST recheck the current revision and write access. Ordinary concurrent human typing MUST require no merge step.
- **FR-009** Participants MUST be able to create, duplicate, delete, rename, enable and reparent entities, edit transforms, add or remove supported components and edit their supported properties through the existing scene controls. Disjoint scene edits MUST merge at independently valid property boundaries. Overlapping stale edits, dependent structural changes and unsafe inverses MUST preserve accepted scene state and produce an actionable result.
- **FR-010** Accepted shared updates MUST enter the host's normal workspace persistence. Desktop uses host Save and dirty state. Playground uses its normal Cloud save and existing recovery behavior. Release of a lease and persistence to storage MUST have separate states. A guest's operation MUST NOT create a separate Cloud workspace.
- **FR-011** A session mutation MUST be tied to a currently admitted peer and an eligible shared document. Remote built-in agents MUST submit validated document operations through the same controlled path. Project binaries, provider credentials, local agent conversations and command execution stay outside the shared mutation channel. Direct host disk writes are external changes and MUST NOT silently overwrite accepted live content.
- **FR-012** Windows and macOS desktop Studio MUST interoperate with Playground in either hosting direction, including for agent leases, conflict recovery and legacy viewer compatibility. The existing room limits and camera presence remain supported.
- **FR-013** English and Russian UI MUST cover read-only state, agent ownership and queue/cancel status, pending work, conflict recovery and session end. Ownership MUST be indicated in text and remain visible without hover. Recovery controls MUST have visible keyboard focus and remain usable in narrow layouts.

### Key Entities

- **Shared document**. A portable text or scene file with stable identity, current path, accepted revision and applicable edit rules.
- **Text operation**. A participant's typed change, with stable text anchors, identity for replay detection and grouping for Undo.
- **Scene action**. A participant's semantic change, including the observed state of affected properties or structural dependencies.
- **Write lease**. Temporary exclusive write access for a single agent run, with an ordered request, declared file set, current authority and deadline.
- **Pending edit**. An unconfirmed proposal held by its author until it is integrated or explicitly resolved.
- **Participant history**. The participant's accepted actions and the inverses that can safely apply.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001** In 20 concurrent two-person text trials, including same-position insertions, competing deletes, Unicode, newline differences and delayed delivery, every client shows the same document. Apply Undo in each direction and verify the other author's independent contribution remains.
- **SC-002** In each mixed-client hosting direction, run two agents against the same file while a person has it open. At most one agent writes the file at a time, the second is shown waiting and proceeds from the updated version, and manual work in another file continues. Verify the same behavior when the first run finishes, cancels and disconnects.
- **SC-003** Exercise a multi-file request with an overlap, a lease expiry, a stale holder write and a canceled waiter. Every request has a visible outcome, and none exposes an unauthorized or partial edit.
- **SC-004** Repeat the manual-edit handoff with one disjoint and one overlapping change. The disjoint change combines without prompting. The overlapping change allows recovery of both versions, and a stale Apply or late duplicate cannot overwrite a third accepted edit.
- **SC-005** In both Studio/Playground hosting directions on Windows and macOS, merge disjoint scene edits, surface an overlapping edit, preserve per-user Undo, then save and reopen the host project with accepted source and scene changes intact.
- **SC-006** Exercise an eight-participant session and the documented two-person walkthrough. Verify keyboard interaction, English and Russian labels, long names and narrow layouts in the code editor, Agent panel and Inspector.

## Assumptions

- Shared text initially consists of editable portable files already included in the AdaScript project session, such as AdaScript sources and project notes. Existing scene documents use their own structured editing path. Binary asset authoring and unrestricted external agents are outside this first contract. Everyone can still use existing shared assets from supported scene controls.
- A person never holds a manual write lease. A file can be open indefinitely and the next agent can still take its turn.
- Agent exclusivity covers bounded write transactions. Planning and reading can happen before a lease, but the agent must recheck the current document after acquiring it. An agent that needs user review releases the lease while it waits.
- The host saves accepted edits in the existing project. Account requirements, session size, lifetime and the portable project scope follow [the existing desktop collaboration contract](../021-studio-collaboration-sessions/spec.md).

## AdaEngine Design

### Scope and ownership

Extend the read-only contracts in [015](../015-editor-collaboration-sessions/spec.md) and [021](../021-studio-collaboration-sessions/spec.md) for mutually editing-capable clients. Use Zed's model of live shared text with collaborator carets as the interaction reference. The agent lease is the Ada Studio behavior proposed for this project. [Zed collaboration overview](https://zed.dev/docs/collaboration/overview) · [Zed text synchronization design](https://zed.dev/blog/crdts)

The existing host is authoritative for admission, file identity, leases, accepted live document revisions and persistence. Native Workbench and Playground editing commands share the same contract. An edit-capable guest opens the project through the existing restricted session workspace and its normal authoring controls. Its temporary files receive accepted state. Native and browser agents use the participant's existing account and tool permissions. They send document operations through the session. A tool request that needs user approval waits for it before entering the write queue.

Use a convergent sequence model for replicated text with stable insertion and deletion anchors. Translate ordinary typing, completion, Undo and other local editing commands through this model instead of sending whole-buffer replacements. Host admission and write-lease ordering determine which operations enter the shared sequence. Specify Unicode and newline behavior and use the same event fixtures on Swift and browser clients. Structured scene operations use the existing validators, entity identities and semantic property boundaries. A conditional inverse must preserve later changes by other editors.

### Lease boundaries and recovery

Queue declared write sets at the host. Requests with intersecting sets advance in arrival order. Disjoint file sets can proceed independently. Grant a requested set together, with a generation and expiry that the host checks on every write. Structural operations check both the file and affected path. On a grant, the agent receives the accepted document version. An agent that discovers a larger write set must submit a new request without holding a conflicting partial set.

At commit, check the lease, the author, the target versions and the entire proposed change before publishing it. Publish the resulting text operations or scene actions as one accepted transaction and release the lease. This keeps intermediate agent edits out of shared documents. Unconfirmed human input from before the lock notice stays local. After release it can be replayed against the current version when the affected range is compatible, or presented for review. On release, integrate any compatible manual edits already awaiting replay before granting the next conflicting agent request. The host can keep serving the queue while other participants finish reviewing unresolved edits. A file-level lease does not require waiting for a manual tab to close or a participant to stop typing before the agent can start. Late work from a former lease holder cannot commit.

Keep live revisions separate from persisted file snapshots. Reconcile reconnects and old file snapshots against the accepted live state. Any host mutation outside the normal admitted session path, including a disk reload, has to be brought through version checks or surfaced as a recovery decision. The existing relay carries bounded messages and supplies peer identity. A client joining or resynchronizing receives active leases along with the live document revision before enabling editing. A capability check preserves the viewer path for older clients.

### Alternatives considered

- Whole-file last-write-wins would allow a stale agent result or editor buffer to erase accepted edits.
- Manual write leases would make a teammate wait for someone to release an open document. This design reserves leases for agent write transactions.
- Per-range agent leases would provide finer parallelism, but ordinary file tools and compound agent changes cross arbitrary ranges. Short per-file leases give both editors a clear boundary.
- A repository merge after every typing session would give collaborators separate heads while they work. Live text operations combine edits as they arrive. A document-level comparison is available for exceptional overlaps.

### Platform and interaction

Desktop Studio uses its AdaUI Workbench and Agent panel. Playground uses its existing DOM editor and Agent panel. The [rendered code and agent proposal](agent-editing-preview.png) and [runnable source](agent-editing-preview.html) show live shared typing, an agent's read-only file and queue state, and an exceptional manual resolution. The [rendered scene proposal](proposal.png) and [runnable scene preview](proposal.html) show the existing scene scope and property-conflict treatment. Admission copy covers both direct and agent editing.

Identify remote carets by name as well as color. Keep the affected document open while leased and preserve its local view. Show the lease owner in the editor and show a waiting writer's status and Cancel in that participant's Agent panel. Use a focused comparison for an unresolved text edit. The inspector retains its nearby field-level action for an ordinary scene conflict. Text and controls stay usable without hover, including in narrow layouts.

### User documentation delivery

- Update **Work together** in [EditorGuide.md](../../Editor/Documentation/EditorGuide.md) and [StudioWeb.md](../../Editor/Documentation/StudioWeb.md) for hosts and guests. Cover text and scene collaboration, file availability, queue and cancellation, exceptional conflict recovery, Undo and host persistence.
- Keep existing guide navigation. Regenerate the offline guide catalog using its maintained sources and applicable translations. Verify the guide links in the catalog.
- Walk through the example with two accounts against a local relay. Both type in one file. One asks an agent to edit that file while the other edits a separate file, then requests a second agent change to the first file. Verify the wait, finish and recovery states before saving and reopening the host project.
- Run the offline documentation check, documentation link check and native and web localization checks. Record the mixed-client walkthrough and rendered checks alongside text, lease and scene conformance evidence.
