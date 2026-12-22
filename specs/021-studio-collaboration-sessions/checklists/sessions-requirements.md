# Requirements Quality Checklist: Collaboration Sessions in Desktop Studio

**Purpose**: Unit tests for the requirements: are they complete, clear, consistent and measurable? This is not a list of implementation checks.
**Created**: 2026-12-09
**Spec**: [spec.md](../spec.md) | **Plan**: [plan.md](../plan.md)

## Security and trust requirements

- [x] CHK001 Is it stated what a received project must never do, and for which triggers? (FR-011: script, build, plugin, import, language server, terminal, agent)
- [x] CHK002 Is "view-only" defined as a list of unavailable actions rather than a label? (FR-010)
- [x] CHK003 Is the persistence of received data bounded to one location and one lifetime? (FR-008, FR-016)
- [x] CHK004 Are all end paths of the guest's copy enumerated? (FR-008: end, leave, restart after crash; Edge Cases)
- [x] CHK005 Is the data that must never leave the host listed by category? (FR-005)
- [ ] CHK006 Does the spec say whether hostile assets decoded by existing decoders are in scope of the safety claim? Not stated; the plan records it as residual risk and hands it to the review. **Gap, low**: add one sentence to Assumptions if the owner wants the claim explicit.
- [x] CHK007 Is the unverified display name addressed? (FR-002)

## Completeness and consistency

- [x] CHK008 Does every acceptance scenario map to at least one requirement? (see `tasks.md` coverage table)
- [x] CHK009 Are the limits stated once and consistently with 015? (FR-004, Assumptions)
- [x] CHK010 Is "shareable project" defined without conflict between FR-004 and the Assumptions? Resolved in the amended spec (2026-12-09): AdaScript project without native targets; files outside the portable set are left out and counted (research D8).
- [x] CHK011 Is the behavior of a pending join request that is never answered defined? Resolved in the amended spec: it stays pending until the guest cancels or the session ends; no separate timeout.
- [x] CHK012 Are mixed-client behaviors defined for both directions? (US3, FR-014)
- [x] CHK013 Is the one-session-per-Studio rule stated? (Edge Cases)
- [x] CHK014 Is behavior without Cloud availability stated? (Edge Cases, Assumptions)

## Measurability

- [x] CHK015 Does each success criterion name a number or a binary observable result? (SC-001 to SC-008)
- [x] CHK016 Is the canary method for SC-003 and SC-005 described well enough to repeat? (quickstart)
- [ ] CHK017 Is "no visible jump" in SC-002 measurable? **Ambiguity, low**: the 300 ms figure is measurable, the jump is not. Tasks T014 and T023 use a recorded pose sequence; the spec could name a tolerance.

## Studio design rules

- [x] CHK018 Is a rendered proposal linked and its coverage and gaps stated? (Visual proposal)
- [x] CHK019 Are bilingual text, tooltips and accessible names required? (FR-017)
- [x] CHK020 Are the states to inspect listed? (Verification section; task T025)
- [ ] CHK021 Are touch requirements excluded explicitly? Mobile Studio is out of scope (Assumptions), so touch rules do not apply. Marked open only because the spec does not say "no touch layout".

## Documentation

- [x] CHK022 Are article location, navigation, example and checks declared? (User documentation delivery)

## Result

CHK010 and CHK011 are resolved by the spec amendment awaiting renewed approval. CHK006 (decoder scope) and CHK017 (jump tolerance) remain optional wording improvements. None blocks implementation.
