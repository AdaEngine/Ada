# Collaboration Convergence

The current branch delivers an implementation slice of the approved design. These gaps
remain open against the current source and platform evidence.

| Area | Requirements | Verified behavior | Remaining work |
| --- | --- | --- | --- |
| Shared text | FR-001–FR-003, FR-007–FR-008 | Browser and Windows cases exercise concurrent inserts, author-specific Undo, Unicode boundaries, line endings, lease races, reviewed-revision checks, and recovery after disconnect. Browser selections track text anchors through peer changes. Replicas reopen a host-recreated path as a fresh document. A rejected desktop host keystroke or committed composition can be copied from its recovery banner. | Guest file creation, rename and deletion still require authoritative file operations. Native caret presence needs publication and rendering. Native host drafts need a shared comparison and safe automatic replay. |
| Agent leases | FR-004–FR-008 | Host authority queues intersecting write sets, permits disjoint grants, expires stale access, cancels requests when an affected published path is deleted, and validates owners. Browser and native host tool paths can apply a patch through the shared buffer. | Native guest Assistant tools, atomic multi-file commits, reserved creation paths, host-known deferred manual replay between queued grants and review for rejected agent proposals are outstanding. |
| Shared scenes | FR-009, FR-012–FR-013 | Browser sessions merge independent entity properties, check revisions and validate structure. When an action conflicts, review lists every proposed field and rechecks the reviewed revision at the host. Browser scene tools use the file lease. | Native scene editor interoperability and native component-codec preflight for collaborative browser scene transactions remain open. |
| Platform and recovery | FR-010–FR-013, SC-001–SC-006 | Focused Windows owner/session tests and Web build/tests ran. Chrome component fixtures showed the remote text caret and a 520 px compound scene conflict in English and Russian. Both fixtures exercised Apply mine. | Run the documented walkthrough with two real relay clients in both host directions. Check the installed Windows and macOS visuals and the full focus, narrow and localized state matrix. |
| Convergence | T015–T024 | The authored guides and navigation are updated. The offline catalog and separate implementation review have been exercised. | Complete the pending feature and platform checks before obtaining final independent approval and marking Done. |

The browser component fixtures use the production editor components and session state with
an in-memory relay. They do not launch the game player or authenticate with a hosted relay.

[Playground collaborator caret](evidence/playground-caret.png) · [Scene conflict in English](evidence/playground-scene-conflict.png) · [Scene conflict in Russian](evidence/playground-scene-conflict-ru.png)
