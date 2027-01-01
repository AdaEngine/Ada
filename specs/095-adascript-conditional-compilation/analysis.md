# Cross-artifact analysis for AdaScript conditions

The approved [specification](spec.md), [plan](plan.md), [language grammar](contracts/conditions.md), [model](data-model.md), [test walkthrough](quickstart.md) and [tasks](tasks.md) agree on the following boundaries. All four P1 stories have an independently observable result.

| Story | Requirements | Tasks | Evidence required |
| --- | --- | --- | --- |
| US1 | FR-001–004, FR-009–011 | T001–006, T012, T015–019, T022–024, T026–028 | SC-001, SC-002, SC-005, SC-007. Inspect final payloads after switching targets, including a restored library. |
| US2 | FR-005–006, FR-012 | T002, T007–009 | SC-003. Vary product releases independently in game and tool hosts. |
| US3 | FR-004–008 | T002, T006, T009, T016, T025–027 | SC-002–004. Compare floor and executing version in VM and native code. |
| US4 | FR-013–016 | T010–012, T020–021, T025–026 | SC-008–009. Compare resolved warnings, blocking diagnostics and an indirect call. |
| Delivery | All 16 requirements | T013–014 | SC-006, article, guide navigation, validation and independent review. |

## Findings

| ID | Severity | Location | Disposition |
| --- | --- | --- | --- |
| A01 | Informational | FR-004, T006 | The portable transport cannot assume a final OS. Retain unresolved destination choices and remove configuration-inactive text before transfer. |
| A02 | Informational | FR-011, T004–005 | Include effective conditions in invalidation. Exercise the same source with changed inputs and a failed reload. |
| A03 | Informational | FR-014, T010–011 | Resolved checks alone cannot protect dynamic calls. Check callable entry in both execution paths. |
| A04 | Informational | SC-002–004, T014 | Host fixtures can establish selection logic. Record missing physical platform execution separately. |
| A05 | Informational | FR-010–011, T015 | Project draft snapshots already track the project revision. Use the same immutable build context in both analyses, including the unsaved overlay. |
| A06 | Informational | FR-004, T016 | The pinned WASI libc supplies POSIX environment symbols. The embedded C target needs its declarations in C17 mode to run Web Player validation. Keep VM permission checks unchanged. |
| A07 | Informational | FR-002, FR-004, FR-011, T017 | A package generator invoked without target options must inherit project settings. Fail before writing if a conditional choice still needs a destination. |
| A08 | Informational | FR-010, FR-011, T018 | Include selected build settings in the browser's schema cache and all AdaScript draft requests. The native player applies the same compiler rules to both revisions. |
| A09 | Informational | FR-003, FR-010, FR-011, T019 | Use a single selection and validation rule for the standalone Web packager and project-aware AdaScript tools. Invalid flags in a different target must stop packaging before any write. |
| A10 | Informational | FR-008, FR-014, T020 | The runtime supports `and`, `or`, `not` with the precedence of `&&`, `\|\|`, `!`. A guard proof must account for both spellings in one expression without adding syntax to directives. |
| A11 | High | FR-014, FR-015, T021 | Keep a declared type across assignment. Parentheses around a receiver must preserve its type and static or instance role. Only infer stable bindings. |
| A12 | High | FR-002, FR-004, FR-010, FR-011, T022 | SwiftPM can serialize host conditions to build tools. A Linux to WASI build actually emitted Linux source. Use explicit export settings first and prevent a Swift destination mismatch. |
| A13 | High | FR-003, FR-010, FR-011, T023 | Commands used a target's flags alongside the top-level type and runtime settings. Project the whole selected profile without leaking run environment values. |
| A14 | High | FR-009, FR-010, FR-011, T024 | Validate the actual active graph before any publication. Preserve import sites and do not demand missing dependencies from inactive code. |
| A15 | High | FR-008, FR-014–016, T025 | String interpolation contains executable expressions. Expose only those expressions to use resolution and predicate lowering while keeping literal text opaque. |
| A16 | High | FR-008, FR-010–011, FR-014, T026 | The native view evaluator and detached preview actions are execution paths. Supply project and gameplay facts and enforce entry checks before a mutation. |
| A17 | High | FR-009–011, T027 | A portable package cannot inherit its sender's deployment guarantees. Check common failures without resolving destination-only branches on the sender. |
| A18 | High | FR-009–010, T028 | Android native export rejects the Debug helper's global `print` from the approved example. Route active VM-only calls through the interpreter while leaving the Release backend free of the stripped helper. |
| A19 | High | FR-007, FR-010, T029 | A SwiftPM plugin can name the same Apple destination as the active project target without supplying a new deployment floor. Retain the matching floor. Omit a floor inherited from a different destination. |
| A20 | Medium | FR-009–010, T030 | A deferred branch in one source cannot excuse missing bindings, namespace members or alias collisions in the shared code of another. Defer export lookup only for modules that can vary. |
| A21 | High | FR-014–016, T031 | A subsequent assignment to a typed local obscures an earlier known use. A conflicting assignment to a parameter can be mistaken for a call on the earlier type. Distinguish reliable straight-line use before a write from ambiguous repeated or captured use. |

Coverage is 16 of 16 requirements and 9 of 9 success criteria. The work preserves the existing package boundaries and grants, declares the guides, requires test-first implementation and retains separate review. No unresolved requirement, contradiction or constitution violation blocks implementation. Approval applies to specification revision `0a10339a`. Convergence adds seventeen corrections within the approved contract. Track execution and platform results in validation.md.

- **Result**: ready
