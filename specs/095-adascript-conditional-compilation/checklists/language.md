# AdaScript language requirements checklist

**Purpose** Assess whether a reviewer can determine the correct result for each source and host.
**Created** 2026-12-31
**Feature** [Approved AdaScript design](../spec.md)

The reviewer marks an item only when the requirements are sufficient. This checklist does not establish implementation status.

## Clarity and consistency

- [x] CHK001 Are configuration, flag precedence, group ordering and malformed directives defined? [Clarity, FR-001–003, FR-009]
- [x] CHK002 Does the design distinguish the compilation destination, deployment floor, runtime OS and wildcard? [Consistency, FR-004–008]
- [x] CHK003 Are the two product versions independent, with explicit behavior in games and Studio tools? [Coverage, FR-006, FR-012]
- [x] CHK004 Are the outcomes for direct, guarded and indirect calls and for non-blocking warnings specified? [Completeness, FR-013–016]

## Edge cases and delivery

- [x] CHK005 Is removal of inactive code measurable in embedded and exported scripts as well as native games? [Measurability, SC-001–002, SC-007]
- [x] CHK006 Are reload failures, location fidelity, compatibility with older compilers, and unchanged permissions covered? [Coverage, FR-009–012, SC-005, Assumptions]
- [x] CHK007 Are user article locations, verified examples, discoverability and platform evidence specified? [Delivery, SC-006, AdaEngine Design]

## Notes

Record any requirement gaps against the relevant item before implementation.

Independent review of specification revision `0a10339a`, the [plan](../plan.md) and the [language contract](../contracts/conditions.md) found no open gaps in these seven criteria.
