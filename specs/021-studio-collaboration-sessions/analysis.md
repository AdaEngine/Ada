# Analysis: Collaboration Sessions in Desktop Studio

**Inspected inputs SHA-256**: `d50a92d624829d3fcd7da84f096c264ec34e492823c287eae01c9512c546620c`

**Reference**: approved spec revision SHA-256 `fc9e7625dd7384c6d837d8f52ee32163cab228f05504df6352dfdefdb04a4edb` (amended on 2026-12-09 after the first analysis; the first revision was `444a1027…0049`).

**Inspected**: `spec.md`, `plan.md`, `tasks.md`, `research.md`, `data-model.md`, `contracts/session-wire.md`, `quickstart.md`, both checklists, `proposal.png`, the supplementary `session-notices.png`, the Ada constitution, and the repository facts cited in `research.md`. Runtime evidence and completion status are recorded separately in `tasks.md`.

## Findings

| ID | Category | Severity | Source | Finding | Status / resolution |
| --- | --- | --- | --- | --- | --- |
| A1 | Requirement conflict, approval | High | `spec.md` FR-004 and Assumptions against `research.md` D8 | The plan read "shareable" as source files only, which differed from the first approved wording. | **Resolved.** The spec now says it (AdaScript project without native targets; files outside the portable set are left out and counted). Renewed approval recorded for `fc9e7625…`. D8 and the plan match the spec. |
| A2 | Underspecification | Low | former CHK011 | No timeout for an unanswered join request. | **Resolved.** The spec states there is no separate timeout; the two-hour limit is the bound. |
| A3 | Ambiguity | Low | `spec.md` SC-002 ("does not visibly jump") | The jump is not measurable. | Open, optional. T014 and T023 use a recorded pose sequence; a tolerance can be named later without changing tasks. |
| A4 | Coverage gap, visual | Medium | `proposal.png` against FR-015 | The original visual omitted the session-ended notices, the one-session message, and the relay-unavailable and sign-in-required errors. | The supplementary `session-notices.png` was explicitly approved on 2026-12-10. Rendered validation is still required by T025. |
| A5 | Evidence limit | Medium | `plan.md` Validation | macOS runs cannot be executed on this machine. | Reported as blocked with CI as the evidence source; not to be claimed as passed. |
| A6 | Residual risk | Medium | `research.md` D3 | Hostile scenes, models, images and audio are decoded in-process by existing decoders. FR-011 covers execution, not decoder defects. | Accepted as residual; handed to the independent review (T027). Optional spec sentence (CHK006). |
| A7 | Dependency | Medium | `research.md` D2, T001 | The adopted prototype is another agent's uncommitted work with unverified build and test status. | T001 verifies it first and copies read only. The owner of the `sj` worktree should be told that native session work continues on this branch. |
| A8 | Compatibility | Low | `research.md` D7 | Studio needs the distinction between transport readiness and individual peer arrival. | An additive readiness stream retains existing transport events. Real local relay checks cover readiness after authentication and room-full handling. Studio and Playground client interoperability remains part of T016, T022 and T023. |
| A9 | Runtime coverage | High | FR-011 and SC-003 | Context and containment tests cover individual paths. A live scene replacement with mixed contained and outside resources still needs a runtime fixture. | T028 extends T019. |
| A10 | Transport lifecycle | High | Host connection-loss edge case | The existing transport treats a broken host socket as terminal, while the specification describes ten seconds of interruption. | T029 verifies the current transport behavior and tracks the required reconciliation. |
| A11 | Windows transport | High | SC-001 and T030 | FoundationNetworking failed to deliver full-size session data frames in a native loopback. | WinHTTP preserves the relay envelope. The native regression passes large and fragmented frames and cancellation. The packaged transfer checks record end-to-end evidence. |

No task expands approved behavior. No duplicates; T004 and T018 both use the shared vectors on purpose (read and write paths).

## Coverage summary

| Item | Covered by | Gaps |
| --- | --- | --- |
| FR-001 to FR-003 | T008, T011, T012, T015 | none |
| FR-004, FR-005 | T009, T016 | none |
| FR-006 | T010 | none |
| FR-007 | T021 | none |
| FR-008 | T017, T022 | none |
| FR-009 | T003 to T005, T018 | none |
| FR-010, FR-011 | T019, T020, T022 | A6 |
| FR-012, FR-013 | T013, T014 | none |
| FR-014 | T001, T004, T006, T023 | none |
| FR-015 | T005, T008, T011, T012, T021 | A4 |
| FR-016 | T008, T023 | none |
| FR-017 | T015, T020, T021, T025 | A4 |
| US1, US2, US3 | T016, T022, T023 | none |
| SC-001 to SC-008 | T016, T022, T023 | SC-002: A3 |
| Edge cases | T005, T011, T012, T014, T017, T021 | none |
| Documentation delivery | T024 | none; article `EditorGuide.md`, navigation `StudioWeb.md` declared with the runner |
| Red and Green evidence, platform checks, independent review | Plan validation section, T026, T027 | macOS: A5 |

## Limits of this analysis

Artifact consistency does not establish desktop behavior or platform support. Local relay, protocol, and catalog checks are recorded in `tasks.md`. T016, T022, T023 and T025 require separate end-to-end and rendered evidence.

## Status

- **Result**: ready
- The plan and task mapping are ready. Open runtime findings and acceptance checks remain release gates.
