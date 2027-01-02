# Specification quality checklist — native flow and calls

[Design](../spec.md) reviewed for completeness on 2027-01-01. Approval is separate.

## Content

- [x] Behavior and proofs are specified independently of the implementation sequence.
- [x] The required backend choices are explicit.
- [x] Movement and range examples have expected outputs.
- [x] All required sections are present.

## Requirements

- [x] No open clarification markers remain.
- [x] The eight requirements have observable outcomes.
- [x] Success includes measured execution and diagnostic results.
- [x] Both typed generators share correctness criteria.
- [x] Stories cover gameplay and compiler contributors.
- [x] Edge cases address limits, allocation, jumps and failure ordering.
- [x] Typed scope and ordinary fallback are distinct.
- [x] Existing platform, ABI and workload boundaries are named.

## Readiness

- [x] Outcomes 1–3 test FR-01 through FR-07.
- [x] Outcomes 4–6 test FR-08 and the independent effect of inlining.
- [x] Documentation and validation expectations are explicit.
- [x] No implementation sequence is imposed.

## Coverage review

| Topic | Status |
| --- | --- |
| Scope, terminology, user interaction and data | Clear in stories and entities |
| Quality, dependencies and measurement | Clear in outcomes 1–6 |
| Integration, failures, constraints and tradeoffs | Clear in FR-01 through FR-08 and design |
| Completion and placeholders | Clear for human review |
| Deferred scope | Other targets, collection iterators and direct ECS storage |

No separate product question was needed. Repository inspection resolved iterator semantics, call boundaries and fuel accounting. Automatic bounded inlining and the off control are proposals for human approval.