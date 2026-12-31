# Desktop voice requirements checklist

**Purpose** Verify the [approved scope](../spec.md) for both desktop hosts. Reviewed on 2026-12-30. A check records review of the requirement, not a runtime test result.

## Consent and packaging

- [x] CHK001 Is package authenticity independent from project consent and device availability? FR-001 and host differences describe all three.
- [x] CHK002 Are offline and retention guarantees defined before and after submission? FR-005 and User Story 1 distinguish preview from the submitted text.
- [x] CHK003 Are supported targets, data, notices and game export behavior clear? See assumptions and distribution.

## Interaction and lifetime

- [x] CHK004 Is each terminal event unambiguous during cancellation and late delivery? FR-003, FR-006 and edge cases cover disposal.
- [x] CHK005 Do insertion, Undo, focus, language and accessible feedback cover both chat surfaces? FR-002 through FR-004 and the composer proposal cover them.
- [x] CHK006 Can the same host contract be exercised without Studio? User Story 3 gives independent checks.
