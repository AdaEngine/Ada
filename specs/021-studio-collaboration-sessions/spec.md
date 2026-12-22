# Feature Specification: Collaboration Sessions in Desktop Studio

**Feature Branch**: `021-studio-collaboration-sessions`

**Created**: 2026-12-09

**Status**: Draft

**Input**: User description: "Make Ada Studio able to work in a collaboration session with other Studios (and Playground): host a session from desktop Studio and join one from desktop Studio, as the follow-up that spec 015 left open as user stories 2 and 3."

**Builds on**: [015 Editor Collaboration Sessions](../015-editor-collaboration-sessions/spec.md), delivered for Playground in PR #264. That specification remains the contract for the wire protocol, relay behavior, limits and trust model. This document specifies what desktop Studio adds. It does not change those contracts.

## Summary

Today a session works only between two browser Playgrounds. Desktop Studio cannot host one, cannot join one and ignores join links. This feature lets a creator share the open project from desktop Studio, and lets a guest open a session in desktop Studio, with live editor cameras, follow and presence. Studio and Playground take part in the same session interchangeably.

Guests stay read-only, exactly as in 015. Synchronized scene editing is a later release.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Host a session from Studio (Priority: P1)

A creator working on a local project in desktop Studio shares a session, sends the code to a friend, and admits them. The friend, in Playground, watches the scene and sees the creator's editor camera move. Nothing is uploaded to Ada Cloud storage.

**Why this priority**: Studio is where projects live. Without hosting, a creator must first move the project to Playground to show it to anyone. This story delivers the visible value on its own, because Playground guests already work.

**Independent Test**: Host a local project from Studio, join from a Playground in another browser profile with a second account, admit the guest, fly both cameras, and confirm each side sees the other's camera with its name.

**Acceptance Scenarios**:

1. **Given** a signed-in creator with a shareable project open, **When** they choose **Share session**, **Then** a join code is shown, the project is not sent anywhere, and the participant list shows only the host.
2. **Given** a pending guest, **When** the host chooses **Let in**, **Then** the guest receives only the portable project file set, with progress on both sides, and the guest opens it view-only.
3. **Given** a pending guest, **When** the host chooses **Decline**, **Then** the guest receives no project data and sees that the request was declined.
4. **Given** a running session, **When** the host saves a change, **Then** guests see the updated scene without losing their camera.
5. **Given** a project that is not shareable, or that exceeds the project limits, **When** the host chooses **Share session**, **Then** Studio explains the reason before creating a session and creates none.
6. **Given** a running session, **When** the host removes a guest or chooses **End session**, **Then** that guest, or every guest, is disconnected and sees why.

---

### User Story 2 - Join a session from Studio (Priority: P2)

A guest receives a code or a join link, opens desktop Studio, signs in if needed, enters the code and waits for admission. The host's project opens in Studio from a temporary copy, view-only, with the host's camera visible and followable.

**Why this priority**: It completes the loop for people who live in Studio. It carries the most risk, because the guest's Studio receives files written by another person, so it follows the hosting story.

**Independent Test**: Host from Playground, join from Studio, and confirm the guest sees the scene and the host's camera, that the project cannot be edited, run or saved from the guest side, and that the temporary copy is gone after leaving.

**Acceptance Scenarios**:

1. **Given** a valid code, **When** the guest enters it in Studio, signs in if needed and the host admits them, **Then** the project opens in Studio view-only from a temporary session folder.
2. **Given** a Studio guest who opens a join link, **When** Studio is not running or is in another state, **Then** Studio opens the join screen with the code filled in and still requires an explicit **Join** action, an account and the host's admission.
3. **Given** a received project, **When** it opens, **Then** no project script, build command, terminal command, language-server task, import step or agent action runs unless the guest takes an explicit action that names the risk.
4. **Given** a Studio guest, **When** they try to save, export, publish, upload to Cloud, build, or ask the agent to edit, **Then** the action is unavailable and says that the session is view-only.
5. **Given** the session ends, the guest leaves, or Studio restarts, **When** that happens, **Then** the temporary folder is deleted, including after a crash.
6. **Given** two participants in one scene, **When** one flies the camera, **Then** the other sees the camera body, view direction and name move smoothly, and **Follow** tracks it until the viewer moves their own camera or chooses **Stop following**.

---

### User Story 3 - Work between Studios (Priority: P3)

One creator hosts from Studio, another joins from Studio, and a third joins from Playground, all in one session.

**Why this priority**: It follows from stories 1 and 2 and needs no new behavior. It exists to prove that the three clients agree on one protocol, which is the main risk of a second implementation.

**Independent Test**: A host in Studio, one guest in Studio and one in Playground. All three see each other's cameras, names and colors; removing one guest leaves the others connected.

**Acceptance Scenarios**:

1. **Given** a Studio host, a Studio guest and a Playground guest, **When** each flies their camera, **Then** each of them sees the other two.
2. **Given** that session, **When** the host saves a change, **Then** both guests receive it.
3. **Given** a Playground host, **When** a Studio guest and a Playground guest join, **Then** the behavior of story 2 holds for the Studio guest.

### Edge Cases

- The host closes Studio, signs out, switches to another project, or loses the connection for more than 10 seconds: the session ends and guests see why. A guest's temporary copy is discarded.
- The host's project is new or unsaved and has no files on disk: Studio asks the host to save it before sharing.
- A host file changes on disk outside Studio while a session runs: guests receive it with the next save, never partially.
- A guest receives a path that escapes the session folder, an absolute path, a reserved name, a link, or a file above the size limits: the session refuses the data, the guest sees an error and nothing is written outside the session folder.
- The guest's disk is full or the temporary folder cannot be created: the guest sees a specific message and the host sees that the guest left.
- A guest reconnects: the relay issues a new ticket only through a new join, and the host admits them again.
- A second session is started or joined in the same Studio: Studio allows one session per running instance and explains why.
- A participant is in another scene: their camera is hidden and the participant list shows which scene they are in. A participant who plays the game is marked **Playing** and their camera freezes.
- The session reaches its two-hour or eight-participant limit: Studio shows a specific message to the host and to a refused guest.
- The Cloud relay is unavailable, or Cloud sessions are not enabled on the server: Studio says so and keeps working offline.
- Studio's viewport shows a 2D scene or a 3D scene: cameras of the other mode are shown as their position and view only.

## Requirements *(mandatory)*

### Functional Requirements

Requirements inherited from 015 (FR-001 to FR-012) apply to Studio unchanged. The following are specific to desktop Studio.

- **FR-001**: Studio MUST let a signed-in creator start and end a session for the open project, and MUST disconnect every guest when it ends.
- **FR-002**: Studio MUST show the host a prompt for each join request, naming the guest's self-reported display name and stating that the name is not proof of identity, and MUST send no project data before the host chooses **Let in**.
- **FR-003**: Studio MUST let the host decline a request and remove an admitted guest at any time.
- **FR-004**: Before creating a session, Studio MUST check that the project is shareable and that the files it would send are within the 015 limits (512 files, 64 MiB, 16 MiB per file), and MUST explain the reason and create no session when it is not. A project is shareable when it is an AdaScript project without native code targets. Files outside the portable set, such as build output and caches, are never sent and never make a project unshareable; Studio tells the host how many files are left out.
- **FR-005**: The shared snapshot MUST contain exactly the portable file set that Playground would send for the same project. It MUST NOT contain agent chat history or attachments, provider settings, keys or tokens, build products, generated output, run configuration, or editor state, in the project metadata or elsewhere.
- **FR-006**: After the host saves, Studio MUST send the changed and removed files to every admitted guest, and MUST never send a file that is half written.
- **FR-007**: Studio MUST let a signed-in user join by code or by a join link. A link MUST fill in the code and MUST still require an explicit **Join** action and the host's admission.
- **FR-008**: A Studio guest MUST receive the project into a session-owned temporary folder that no other project, recent-projects list, search index, backup or sync feature picks up. Studio MUST delete the folder when the session ends, when the guest leaves, and on the next start after a crash.
- **FR-009**: Received data MUST be validated before it is written: counts and sizes, portable relative paths with no traversal, no links and no reserved names, finite numbers, and display names as plain text of at most 64 characters. A violation ends the transfer and writes nothing outside the session folder.
- **FR-010**: A Studio guest MUST be view-only. Saving, export, publishing, Cloud upload, build, run of project code, terminal, agent edits, file creation, rename and delete MUST be unavailable and MUST say why.
- **FR-011**: Opening a received project MUST run nothing from it. No script, build command, plugin, import step, language-server task, terminal command or agent action starts without an explicit guest action that names what will run.
- **FR-012**: Studio MUST publish and show presence as defined in 015 (FR-008 to FR-010): scene path, camera position, rotation, projection, orthographic scale, selected entity and play state; sent only on change, at most 15 times per second; never stored. A new participant MUST receive everyone's latest presence immediately.
- **FR-013**: The viewport MUST show each remote participant as a colored camera with name tag and view direction, MUST outline the entity they selected, and MUST offer **Follow** and **Stop following**.
- **FR-014**: Studio and Playground MUST interoperate in both directions on the existing protocol version. Any protocol change MUST be additive and keep older clients working.
- **FR-015**: Studio MUST end or fail a session with a message that states the cause (host left, removed, declined, limit reached, connection lost, invalid data, relay unavailable, not signed in).
- **FR-016**: Studio MUST NOT store session payloads or presence anywhere except the guest's temporary folder, and MUST NOT create a Cloud workspace or storage object for a session.
- **FR-017**: All new text, tooltips and accessible names MUST exist in English and Russian, and the new controls MUST follow the Ada Studio visual design rules.

### Key Entities

- **Session**: join code, host, expiry, participants, state (waiting, running, ended with a reason). One per running Studio.
- **Participant**: peer, self-reported display name, color, role (host or guest), latest presence.
- **Session snapshot**: the shared files with size and checksum, and a revision that grows with each host save.
- **Session folder**: a guest's temporary, session-owned copy of the snapshot, with a marker that identifies it as a session copy.
- **Join link**: a link that carries only the join code.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A guest sees a 20 MiB project open within 60 seconds of admission on a normal connection, whether the host is Studio or Playground.
- **SC-002**: A remote camera movement appears within 300 ms on the same continent and does not visibly jump during continuous flight.
- **SC-003**: In a test project that contains script, build, import, terminal and agent triggers that write a marker, a Studio guest who opens it and leaves ends with zero markers written.
- **SC-004**: After a session ends by every path (leave, end, removal, crash and restart), no session folder remains in 100% of runs.
- **SC-005**: A project seeded with a fake provider key, an agent chat and build output sends none of them: a guest's copy contains none of those canaries in 100% of runs.
- **SC-006**: With seven guests connected, the host Studio's viewport frame rate drops by no more than 5%.
- **SC-007**: A session with one Studio host, one Studio guest and one Playground guest completes the story 3 scenarios without a protocol error.
- **SC-008**: After a session, Ada Cloud storage holds no new object or workspace record for any participant.

## Assumptions

- Any signed-in account can host or join; no Cloud Pro requirement, as in 015.
- The host stays online for the whole session.
- Desktop Studio means the macOS and Windows distributions. Linux follows when its distribution supports Cloud sign-in. Mobile Studio is out of scope, as in 015.
- A shareable project is an AdaScript project without native code targets. Only its portable files (015 and FR-005) are sent; the other files in its folder are left out and counted, not refused. Studio explains any project that is not shareable before creating a session. Whether native-code projects can be shared later is out of scope.
- A join request that the host does not answer stays pending until the guest cancels or the session ends. There is no separate timeout; the two-hour session limit is the only bound.
- Cloud sessions are enabled per server. The production edge currently answers 404 for `/v1/multiplayer/*`; enabling sessions in production is a separate deployment decision, and this feature is testable against a local relay.

## Open decisions for review

1. **Running a received project.** Default in this draft: a Studio guest can never run a received project's code in this release. The alternative is a per-session confirmation that names what will run. The default is safer and is easy to relax later.
2. **Existing guest prototype.** An uncommitted prototype of the Studio guest (protocol, viewer, camera overlay, link router) exists on branch `codex/studio-session-join`. Default in this draft: use it as the starting point for the plan and review it against FR-008 to FR-011 before reuse, rather than rewriting it.
3. **Admission for each guest** (015 FR-003). Default in this draft: yes, per guest, as in 015.

## AdaEngine Design

### Contract and ownership

- **Contract**: spec 015 defines messages, limits, relay rules and trust. This feature adds a second implementation of the same protocol, in Swift, inside the editor. It adds no message and no Cloud API.
- **Transport**: Studio uses `CloudWebSocketTransport` from `AdaMultiplayer` against the existing editor-purpose relay. Whether the session logic lives in the editor module or in a shared module is decided in the plan.
- **Host**: reads the open project through the editor's project store, builds the portable snapshot, and forwards changes on save.
- **Guest**: writes only to the session folder and opens it through a dedicated view-only project mode that disables the actions in FR-010 and FR-011 at their source rather than in each screen.
- **Viewport**: the native scene viewport draws remote cameras and offers Follow.
- **Links**: the existing project-open URL router receives join links. Playground links and Studio links carry only the code.

### Alternatives considered

- **A native-only protocol for Studio.** Rejected: it would split Studio and Playground users into separate sessions, which is the point of this feature.
- **Shared workspace through Ada Cloud.** Rejected in 015 and unchanged: projects must not be stored in Cloud for this purpose.
- **Embedding the browser implementation in Studio.** Rejected: the guest needs native file handling, native viewport cameras and a stricter execution barrier than a web view gives.

### Platform impact

Desktop Studio on macOS and Windows, interoperating with Playground. Mobile Studio, Linux Studio distributions without Cloud sign-in, and Community game multiplayer are not affected.

### Visual proposal

The rendered proposal [proposal.png](proposal.png) (source [proposal.html](proposal.html), colors from the native dark theme) shows: the host's session panel with the code, an admission prompt, the participant list and the remote camera with its name tag and selection outline; the refusal dialog for a project that cannot be shared; the guest in a view-only session copy with disabled actions and their reasons; and the join, waiting and receiving states. It is the revision to approve before any production UI work. It does not cover the Russian long-label, narrow-window, error and hover states, which are checked on the rendered result as the verification section requires.

### User documentation delivery

- **Article**: extend **Work together** in `Editor/Documentation/EditorGuide.md` with hosting and joining from Studio, view-only rules, what is and is not sent, and what is removed afterward. Replace the sentence in `Editor/Documentation/StudioWeb.md` that says hosting and joining from desktop Studio is not available.
- **Navigation**: the offline documentation catalog `Editor/Sources/AdaEditor/Assets/Documentation/catalog.json` lists the article, regenerated with the existing script, in English and Russian.
- **Verified example**: the two-participant walkthrough of stories 1 and 2, run against a local relay, is the example, and its steps are checked against the article text.
- **Docs checks**: the repository documentation checks and the localization check pass.

### Verification

- Unit tests for message validation, path safety, snapshot assembly and the session state machine, driven by the same fixtures that the Playground tests use, so both implementations accept and refuse the same bytes.
- An interoperability run in each direction between Studio and Playground against a local relay.
- A hostile-input run: traversal paths, oversized files, links, wrong counts and malformed JSON must write nothing outside the session folder.
- A rendered check of every new screen on macOS and Windows, in English and Russian, in the default, hover, focus, disabled, error and long-label states.
