# Native runtime extensions consistency review

- **Result**: ready

| Requirement | Coverage | Observable evidence |
|---|---|---|
| FR-001–FR-003, US1.1–2 and US3 | T002, T006, T008 and T010 | Real ZIP install and update, local approval, copied project and disabled state |
| FR-004, US1.3–4 and SC-003 | T004, T005 and T007 | Two API namespaces with the same method, build and workspace diagnostics, no DLL execution by static tooling |
| FR-005 and SC-005 | T003, T005 and T010 | Windows entry negotiation and one initialization and shutdown per game process |
| FR-006, US2 and SC-002 | T007 and T010 | Relocated player, enabled-only inventory and rollback on invalid export |
| FR-007 and edge cases | T003–T008 and T010 | Bounded archive reads, path and ABI validation, failed initialization and retained old versions |
| FR-008 | T007, T010 and T011 | Existing project and Steamworks 1.x regressions |
| SC-001 | T002–T005 and T010 | Two independent DLLs called through an unchanged player binary |
| Documentation | T009 and T011 | Discoverable article, checked offline snapshot, working C and AdaScript sample, independent review |

| Finding | Severity | Resolution |
|---|---|---|
| N001. Existing module lowering flattens top-level names. | Resolved in plan | The contract assigns a distinct imported class namespace and keeps overlapping names as class methods. The ordinary graph remains responsible for top-level collisions. |
| N002. The existing ZIP installer has a text-only package contract. | Resolved in plan | The new format reuses the picker and bounded decoder with separate package rules. |
| N003. Reload and export could resolve new or duplicated descriptors. | Resolved in plan | Pin the validated game session and regenerate wrappers only from the receiving project's package inventory. |

The approved path is `extensions/<id>/`. The design checklist and package builder checks are complete. Windows smoke tests loaded both reference DLLs, verified their lifecycle and exercised declared delayed imports and forwarded exports. Compiler tests verified namespace isolation and mandatory argument diagnostics. Studio installed and approved both ZIPs. Window Play and a portable export copied to another directory each produced `SCORE=15` and `DIALOGUE=Hello, Ada` and shut down both DLLs. Focused Windows tests cover selected files, copied projects, disabled packages and Steamworks regressions. The full contribution review still needs its platform matrix and repository-wide checks.

The final Windows build passed 15 focused Studio tests. The settings panel and approval dialog were inspected on Windows, including ZIP selection, Escape and Cancel dismissal, and the 12-point actions matched to Save Project Settings. English and Russian message keys and placeholders passed the localization check.
