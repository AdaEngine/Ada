# Coverage review

- **Result**: ready

The approved specification, plan, tasks, supporting contract, ownership table and both requirements checklists agree with the Ada constitution. Implementation evidence is still pending.

| ID | Category | Severity | Locations | Resolution |
| --- | --- | --- | --- | --- |
| A01 | Measurement | Informational | spec §Panel movement, contracts/performance §1, T001/T007 | Report panel motion separately from CPU work and compositor presents. An equivalent GPUI measurement would be required to claim parity. |
| A02 | Ownership | Informational | spec FR-2/FR-4, data-model §Timeline, T002/T008–T011 | Exercise hierarchy changes and stale selection on the real input path. |
| A03 | Platform | Informational | spec §Assumptions, quickstart §4–5, T017/T018 | Validate on the Windows host. Identify missing runtime evidence explicitly instead of inferring it from a build. |

FR-1 and scenario 1 map to plan phase 2, T002–T007 and CHK001/002/006. FR-2 and scenario 2 map to phase 3, T002/T008–T011 and CHK003/007. FR-3 and scenario 3 map to phase 4, T012–T015 and CHK004/008. FR-4 and FR-5 apply across those tasks and phase 5, T016–T018 and CHK005/009/010. The three stories include production regressions before changes, paired measurements and functional verification. The final phase covers articles, navigation, examples, validation and review. No task changes the approved visual, scheduling, format or quality contract. No blocking requirement gaps were found.
