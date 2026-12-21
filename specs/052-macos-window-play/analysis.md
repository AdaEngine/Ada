# Coverage and constraints

FR-001 maps to T001/T002 and SC-001 through a process adapter plus a staged
PID check. FR-002 maps to T002/T004, retaining destination-specific guards
and the native-resolution scene. FR-003 maps to T001/T003/T004 via exit
notification, Stop and a new session. FR-004 maps to T003/T004 through the
existing protocol. T005 covers SC-003. The resource contention in SC-002
is measurable separately from session correctness. No blocking conflicts.
Risks include buffered stdout, startup cancellation, process exits during a
write, and orphaned player windows. Check those explicitly on macOS.

| ID | Category | Severity | Source | Resolution |
| --- | --- | --- | --- | --- |
| A1 | Lifetime | Informational | FR-003, T001/T003 | Test native child exit and Stop. |
| A2 | Evidence | Informational | SC-002, T004 | Compare the same completed game frames. |
| A3 | Compatibility | Informational | FR-002, T002 | Limit the desktop adapter to native destinations. |

- **Result**: ready
