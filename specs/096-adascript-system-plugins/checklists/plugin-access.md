# Requirements checklist for desktop plugin access

**Purpose** Review authority, lifecycle and independence before release.

**Created** 2026-12-31 · [Feature](../spec.md)

This reviewer-owned checklist was generated through `speckit-checklist`. A reviewer marks `[x]` only for a satisfied requirements-quality criterion. It never indicates implementation completion.

## Consent

- [ ] CHK001 Are installation, static checks, grant review and activation distinct and observable for both package formats? [Clarity, FR-01, FR-02]
- [ ] CHK002 Does the design identify which content, binding or project changes invalidate a decision? [Completeness, FR-02, What the developer approves]
- [ ] CHK003 Do the rights shown in each proposal match the resource and program limits in the text, including OS privileges? [Consistency, FR-02, Studio interaction]
- [ ] CHK004 Are file replacement, redirect, resolved peer and process argument decisions specified before their corresponding effects? [Coverage, FR-03, SC-06]

## Lifecycle and portability

- [ ] CHK005 Can a reviewer distinguish rollback, user cancellation, timeouts, normal exit and stale delivery? [Measurability, FR-04, SC-03]
- [ ] CHK006 Are ownership, unknown length, access narrowing, alias invalidation and crash outcomes explicit? [Completeness, FR-05, SC-04]
- [ ] CHK007 Are restrictions on speech selection and legacy fallback consistent with the earlier offline dictation contract? [Consistency, FR-06, SC-05]
- [ ] CHK008 Does the acceptance test distinguish a changed script from a rebuilt Studio or a provider-specific switch? [Measurability, FR-06, SC-01]
- [ ] CHK009 Does the scope matrix account for static tools, denied hosts and compatibility with older packages? [Coverage, FR-07, SC-07]
- [ ] CHK010 Are the author workflows, distribution locations and independent sample checks named? [Traceability, FR-08, SC-06]

## Notes

`speckit-implement` reads these markers and never edits them. Keep findings with the relevant ID. See [the ownership model](../data-model.md) and [the verification guide](../quickstart.md).
