# Specification and plan analysis

- **Result**: ready

| Approved coverage | Tasks | Required evidence |
| --- | --- | --- |
| FR-001, FR-007 | T003 | Separate signed platform artifacts and shared provider tests |
| FR-002, FR-005, FR-008, SC-001, SC-003 | T001, T002, T005 | Second-provider fixture, host mismatch, verified activation, actual process-tree cancellation |
| FR-003, FR-004, SC-005 | T002, T004, T005 | Real panel launch, checked preview and save, rendered locale and layout evidence |
| FR-006, SC-002, SC-004 | T001, T003, T004, T005 | Compatibility and upgrade checks, native Linux staging, RTX 4070 inference, portable asset playback |

The host owns launch and artifact validation. The separate plugin owns runtime provisioning and provider behavior. The RTX 4070 and native Linux staging are separate evidence requirements. Native compilation or NVIDIA sample decoding alone does not establish text-conditioned generation.
