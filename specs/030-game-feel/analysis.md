# Coverage

- **Result**: ready

| ID | Category | Severity | Source | Resolution |
| --- | --- | --- | --- | --- |
| A1 | Size | Risk | SC1, plan validation, T003–004 | Keep searchable summaries short and exercise the unmodified greeting test. |
| A2 | Evidence | Risk | SC2, quickstart, T003–005 | Run each example as a review. Label unavailable game runs. |
| A3 | Provenance | Risk | Design source, T002 and T006 | Separate the concept credit from previous workflow attribution in the skill, guide and export test. |

FR1 and FR2 map to T002–003, FR3 to T005, FR4 to T003–004 and FR5 to all three examples. SC3 maps to T006–007. CHK001–005 cover these requirements and the existing contract. No conflicts or unowned requirements identified. Final validation and review remain separate evidence.

## Validation boundary

After Red, a concurrent change added JavaScriptKit to the root dependency lock. Validation continued in a local copy with the original lock, existing local changes and the same task inputs. Compare all scoped files byte for byte with the primary checkout. The native tests use a previously built test executable with current resources. The exercise in quickstart.md covers responses without live gameplay.
