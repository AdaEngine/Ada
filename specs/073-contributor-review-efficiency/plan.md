# Implementation plan

**Approved specification**: [spec.md](spec.md), `f083b7276884899d35f922a31439b421c604bbc29c80c85efc27eade74350b62`

## Design and ownership

- Implement complete task Review preflight in the contributor CLI. Resolve the profile once for preflight and execution. Reject definite blockers before creating, running, or replacing a report. A standalone `preflight --task` uses the same profile and recipe arguments. Preserve the existing hook, CI and publication paths and valid Spec Kit report reuse.
- Detect explicit selected blockers and conclusively unavailable bare executable names in the effective check environment. Reuse adapter prerequisite knowledge for SwiftLint and the offline secret scanner where applicable. Relative or generated executables and artifacts with uncertain availability remain execution-time requirements.
- Add `diagnostics --report --check` to the contributor CLI. Read one retained local log, verify its digest while scanning bounded fragments, and return a UTF-8 bounded JSON view with priority diagnostics or a short fallback. Keep full outputs, report schema, and verification rules unchanged. Complete Review prints a pointer for failed or blocked checks with a previewable log.
- Keep root requirements and scoped guidance discoverable. Move the Studio UI rules verbatim to the contributor knowledge area and preserve the root section anchor. Put detailed Swift and tooling rules in the existing Swift and validation references.
- Update the maintained contributor workflow design, the contributor validation guide and its Spec Kit navigation. Demonstrate both commands against controlled CLI fixtures.

## Validation and platform evidence

- Use Windows CLI integration tests for blocked, ready, quick/stateless and report-integrity paths. Test portable executable discovery under scoped environments and log previews for mixed encoding, arbitrarily long lines, terminal controls, and failures with or without recognized diagnostics.
- Capture real Red, Green and Refactor using the same scoped Python assertions. Run the entire required runner profile and independent Ada review. Engine and Studio runtime checks are outside the selected tooling profile.
- Re-run the baseline benchmark with the same fixture and log samples, compare exact profile/check evidence on success, and report approximate `o200k_base` token sizes and observed wall time. Compare historical timing separately from the benchmark.

## Documentation delivery

- Contributor-facing guide: `Documentation/ContributorValidation.md`.
- Navigation: `Documentation/SpecKit.md`. Verify both CLI examples, the local links, and the moved agent-guidance links through the normal content check.
