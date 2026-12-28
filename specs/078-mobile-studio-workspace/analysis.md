# Mobile workspace coverage

- **Result**: ready

| ID | Coverage and sources | Severity | Resolution and evidence |
| --- | --- | --- | --- |
| M1 | Project entry, search and fallback, spec lines 13–23 and FR-001/002, plan line 25, T002–T004 | Clear | Test an older library, recency, duplicate names, absent and invalid entry files against saved projects. |
| M2 | Editing, selection and concurrent saves, FR-004/007, plan lines 26–28, T003, T005, T008 | Clear | Exercise selection in both directions, invalid input, history, newer disk content and reopen. |
| M3 | Poses and controls, spec lines 25–35 and FR-005/006/008, plan line 27, T006–T007 | Clear | Use the approved captures and verify hold cancellation, keyboard, touch and retained draft on real mounted layouts. |
| M4 | Runtime versus editing, spec lines 37–52, FR-003/007, plan lines 26–28, T008–T009 | Clear | Explicit Play owns launching, verify restart, pause, recovery and return with the same project. |
| M5 | Documentation and validation, spec lines 73–102, plan lines 19–21 and 34–36, T010–T011 | Clear | Check the DocC article, navigation, offline guides and execution of the example. |
| M6 | Completed file references, US3/AC1 and FR-007, T012 | High | A single link hides other files. Present all completed diffs, recheck containment on tap and report a missing file. |
| M7 | Capture error text, FR-006 and US3/AC2, T013 | Low | Use the same localization path as the playback controls and verify both catalogs. |

The approved later bottom bar refinement governs horizontal bottom tabs. The existing rail remains applicable at the side. The two checklists cover scope and interaction requirements. All three stories have a production owner and observable outcomes. There are no unresolved design conflicts. Implementation, native runtime evidence and independent review remain pending.
