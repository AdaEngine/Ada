# Game UI Requirements Checklist: Game UI That Belongs to the Game

**Purpose**: Check that the requirements for agent-built game interfaces are complete and unambiguous

**Created**: 2026-12-08

**Feature**: [spec.md](../spec.md)

**Review Ownership**: Reviewer-owned. `[x]` means the requirement text satisfies the item, not that
implementation is done.

## Completeness

- [ ] CHK001 Is the baseline defined for every genre family, with the rule for absent mechanics? [Spec §FR-005]
- [ ] CHK002 Are behaviors for new and existing games both defined? [Spec §FR-007]
- [ ] CHK003 Are pause and outcome screens covered, including games that cannot be won or lost? [Spec §FR-006]
- [ ] CHK004 Are the user documentation, example and limits named? [Spec §AdaEngine Design]

## Clarity

- [ ] CHK005 Is "permanently visible HUD group" clear enough to count the same way twice? [Spec §US3]
- [ ] CHK006 Is "textured" clear for a recorded flat look? [Spec §FR-010]
- [ ] CHK007 Is the difference between "not delivered" and "manual" stated? [Spec §Edge Cases]

## Consistency

- [ ] CHK008 Do button state requirements agree with what the current button style can show? [Spec §FR-014]
- [ ] CHK009 Does "no default look" agree with shipping recipes that have placeholder art? [Spec §FR-012, §FR-016]

## Coverage and measurability

- [ ] CHK010 Are touch, muted sound and long text covered? [Spec §Edge Cases]
- [ ] CHK011 Can each success criterion be scored from the recorded builds? [Spec §SC-001 to §SC-005]
- [ ] CHK012 Is the order of the "before" builds and skill edits stated? [Spec §Success Criteria]
