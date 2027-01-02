# Performance requirements review

**Purpose** Check parity and workload integrity before implementation.
**Created** 2027-01-01 · [Specification](../spec.md)

Reviewers own this checklist. A checked item records approval of the requirement's quality.

## Performance

- [x] CHK001 Are the milestone and per-action parity target independently measurable? [SC-002, SC-003]
- [x] CHK002 Are the warm-up, sampling boundary, ordering and diagnostic cases specified? [FR-001, FR-004, FR-005]
- [x] CHK003 Are shared runtime gains separable from screen changes? [US3, FR-003]

## Correctness

- [x] CHK004 Are changes under stable IDs, view state and uncertain inputs covered? [FR-002]
- [x] CHK005 Are visual and interaction checks explicit across all nine cases? [US1, US2, SC-001]
- [x] CHK006 Are ownership, platform scope, limitations and documentation unambiguous? [SC-004, AdaEngine Design]

## Notes

Implementation reads this checklist without modifying reviewer decisions.
