# Rendering Requirements Checklist: Dynamic Global Illumination, Milestone 1

**Purpose**: Check the quality of the requirements before and during review. Reviewer-owned.
**Created**: 2026-12-05
**Feature**: [spec.md](../spec.md)

## Completeness and clarity

- [ ] CHK001 Is the set of occluding geometry stated for every mesh kind the engine draws? [Spec FR-003]
- [ ] CHK002 Is the receiving behavior of blended surfaces stated? [Gap, research R4]
- [ ] CHK003 Is "only sky and environment diffuse light" unambiguous for the flat ambient fill? [Spec FR-007]
- [ ] CHK004 Are fallback reasons required for each unsupported case? [Spec FR-009, SYS-005]
- [ ] CHK005 Are release conditions for per-view resources listed? [Spec Edge Cases]

## Measurability

- [ ] CHK006 Is the 5% room criterion tied to a defined reference surface and sky? [Spec US1]
- [ ] CHK007 Does "settles within 30 frames" define what settled means? [Spec US1]
- [ ] CHK008 Is the benchmark scene for the budgets defined? [Spec SC-003, SC-004]

## Platforms and safety

- [ ] CHK009 Is it clear what Done requires when macOS or Linux evidence is missing? [Spec SC-001]
- [ ] CHK010 Are limits stated for every value read from a cache file? [Spec Edge Cases, FR-011]
