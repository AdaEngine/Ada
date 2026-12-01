---
description: AdaEngine implementation tasks tied to behavioral evidence
---

# Tasks for [feature name]

Use the approved spec, implementation plan, and any relevant supporting artifacts.
Assign sequential IDs, identify user stories where applicable, and name exact owned paths.
Mark a task `[P]` only if its prerequisites are met and it can run without concurrent edits to the same files.
The stages below illustrate the format. Replace the examples with concrete tasks for this change.

## Setup

- [ ] T001 Confirm the approved spec, scoped paths, contributor documentation and validation tools.

## User Story 1 — [name]

State the observable outcome, independent acceptance check, dependencies, and affected platforms.
For every testable behavior slice, record Red on the production path before implementation, then
Green and the applicable Refactor check using the Ada runner. Describe any justified TDD exception.

- [ ] T002 [US1] Reproduce or express the expected behavior with a focused test in [test path].
- [ ] T003 [US1] Implement the behavior in [source path] and record passing evidence.

Repeat this section for additional stories with distinct task IDs. Keep blocked work visible.

## Delivery and review

- [ ] T004 Write or update the contributor or user guide, navigation and verified example in [documentation paths].
- [ ] T005 Run the applicable Ada validation profile and record evidence for [platforms and scenarios].

After convergence and applicable checks, obtain independent Ada review for the current snapshot.
Verify Done with the Ada runner once the reviewer approves. Follow repository Git instructions.
