# Tasks: Collaborative Editing for People and Agents

## Phase 1 - Setup

- [x] T001 Confirm worktree and design approval. Restore the locked web dependencies and verify native tooling prerequisites.
- [x] T002 Register exact task paths, record the plan and prepare the isolated native editor build prerequisites.

## Phase 2 - Host authority and negotiation

- [x] T003 [P] Add web production-session Red, Green and Refactor for authenticated exclusive leases, overlapping queue, disjoint grants, cancellation, expiry, order and legacy opt-in. Own `Editor/WebUI/src/collab/session.js`, `Editor/WebUI/src/collab/leases.js` and `Editor/WebUI/test/collab-session.test.mjs`.
- [x] T004 [P] Add native production-session and lease tests, then mirror the authority with explicit host monotonic time and the existing pacer. Own `EditorSessionHost.swift`, `EditorSessionHostWire.swift`, `EditorSessionGuest.swift`, `EditorSessionProtocol.swift`, `EditorSessionWriteLeases.swift` and nearest native tests.
- [ ] T005 Synchronize capability, active locks and revision handoff across both clients. Add shared fixtures for [WriteLease.paths](data-model.md#writelease), duplicate grants, expiry and generations. Verify both negotiated modes.

## Phase 3 - Live text

- [ ] T006 Add shared vectors for the [TextOperation](data-model.md#textoperation) sequence and Unicode policy, then implement the replicated document model and per-author inverses. Exercise insertion, deletion, Undo and reordered events through both session authorities.
- [ ] T007 Connect native Workbench and AdaUI editing commands, selection and presence to the live buffer. Exercise typing, paste, completion, formatting and committed IME via ordinary controls.
- [ ] T008 Connect CodeMirror transactions and Playground commands to live buffers without enabling guest Cloud persistence. Verify typing/Undo, carets, incremental updates, rename and stable document identity.
- [ ] T009 Connect shared project file create, rename and delete to authority and persist confirmed edits in the host workspace. Exercise replica reset, old snapshots, resync and guest restrictions.

## Phase 4 - Agent writes and conflict recovery

- [ ] T010 Implement lease-mediated native built-in agent and Playground agent tools, queue status, cancellation, renewal and atomic multi-file commits on the current accepted state. Verify tool consent precedes lease acquisition and stale holders cannot write.
- [ ] T011 Add lock status, queued agent controls and keyboard-usable conflict recovery from the approved proposal. Cover [PendingEdit](data-model.md#pendingedit) recovery, late typing at the lock boundary and revision recheck on explicit Apply.
- [ ] T012 Exercise two interacting agents and a manual user on supported mixed-client combinations to prove disjoint progress and safe handoff.

## Phase 5 - Structured scene collaboration

- [ ] T013 Submit [SceneAction](data-model.md#sceneaction) through both scene-authoring paths and apply accepted results through host save state and guest models. Exercise independent fields, entity identity, structural dependencies and atomic edit history.
- [ ] T014 Integrate semantic collision UI, safe Undo and Redo and read-only Inspection during an agent lease. Prove camera, selection and saved values survive live updates.

## Phase 6 - Delivery and review

- [ ] T015 Update desktop and browser guides, user-facing navigation and generated offline catalog. Run the [validation walkthrough](quickstart.md), links and localization checks.
- [ ] T016 Run both affected suites, platform runtime validation and rendered English/Russian normal and narrow layouts. Record selected evidence and declared blockers.
- [ ] T017 Run Spec Kit convergence, fix gaps, then run Ada Review, independent review and Done against the final worktree.

## Dependencies and parallel work

After setup, Web and Swift authority tests and implementations can run in parallel because their source
and test files are disjoint. They converge on the negotiated wire contract before mixed-client tests.
After live revisions are running, native source editor wiring and CodeMirror wiring also have disjoint
owners. Agent lease integration and structured scene operations use the accepted revision path.

## Phase 7 - Convergence

- [ ] T018 Close T005 and T012 with shared lease fixtures and hosted Studio/Playground walkthroughs in both directions. Verify old path generations, legacy negotiation and disputed release order against FR-004–FR-007 and FR-012.
- [ ] T019 Complete T007 and T008 by publishing and rendering the desktop caret and selection over the portable text protocol. Verify regular typing, IME, completion and formatting in the installed editor against FR-002–FR-003 and FR-013.
- [ ] T020 Complete T009 with authoritative guest file creation, rename and deletion. Validate creation reservations, lease retirement, old submissions and recreated paths against FR-004, FR-007 and FR-010–FR-011.
- [ ] T021 Complete T010 with native guest Assistant tools and atomic multi-file staging and commit. Exercise disjoint requests, cancellation, stale grants and rejected agent draft recovery against FR-004–FR-008.
- [ ] T022 Complete T011 with desktop host draft comparison and automatic replay of safe edit operations before the next intersecting lease. Confirm current revision checks and recovery of both proposals against FR-007–FR-008.
- [ ] T023 Complete T013 and T014 with native scene transactions, codec validation of collaborative edits, and shared per-author history in both host directions against FR-009 and FR-012.
- [ ] T024 Complete T015–T017 with the eight-person and documented two-person walkthroughs, installed Windows and macOS visuals, and a fresh independent review of the final source and platform evidence against FR-013 and SC-001–SC-006.
