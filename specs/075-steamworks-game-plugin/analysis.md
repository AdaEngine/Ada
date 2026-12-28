# Steamworks consistency review

- **Result**: ready

| Approved behavior | Planned work and evidence |
| --- | --- |
| FR-001 and SC-001 | T010 and T014 produce the ZIP and verify the actual Store listing. T002 proves project-local installation. |
| FR-002 and SC-004 | T002 and T003 use the existing ZIP entry point, preserve working receipts, and exercise an invalid update. T008 checks export rollback. |
| FR-003 | T004 preserves compatible project settings and keeps SDK selection local. T010 excludes Valve files and credentials. |
| FR-004–FR-005 and SC-002 | T005–T009 share the AdaScript runtime and Steam lifecycle. T012 exercises a client and partner app with Steam-confirmed state. |
| FR-006–FR-007 and SC-003 | T005, T007 and T008 exercise disabled and unavailable behavior. T008–T009 stage only the intended Steam files for Windows. |
| User documentation | T011 includes Studio Topics, Tools and Build & Export links, the offline snapshot, and the same opt-in AdaScript example as the ZIP. |

The plan preserves the existing generic Store kinds and isolates Steam API execution
to opted-in game sessions. A standalone Windows executable hosts the existing
interpreted AdaScript runtime. No independent review or live partner evidence has
been claimed. Publication needs the authorized Store sign-in. Live Steam
validation needs the official SDK, test app, achievement, depot and entitlement.
