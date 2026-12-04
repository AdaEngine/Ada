# Requirements review

- [ ] Does the ownership boundary cover the panel, localization, worker, model adapter and release configuration? [FR-001, FR-002]
- [ ] Are installation, per-project enablement and rollback distinct operations with observable outcomes? [FR-003, FR-005]
- [ ] Are the data sent to the worker and the host's acceptance criteria for a returned clip specified? [FR-004]
- [ ] Is the fate of a pending result clear when the project, rig or installed version changes? [FR-004, FR-005]
- [ ] Are the old ZIP transition, existing clips and existing model caches covered? [FR-006]
- [ ] Do the Windows acceptance checks cover a clean package, live generation, cancellation, visual states and saved playback? [SC-001 through SC-004]
