# Feature Specification: Faster Contributor Review and Smaller Agent Context

**Work item**: `073-contributor-review-efficiency`
**Kind**: Improvement
**Status**: Draft for design approval
**Input**: Implement early Review prerequisite checks, shorten the root agent guide, and produce compact log diagnostics. Preserve required validation and measure time and context savings.

## User Scenarios & Testing

### User Story 1 - Discover Review blockers before builds start (P1)

A contributor prepares Review for the current task. They learn which required recipes, commands, or known host requirements are missing before the runner launches a build, test, or runtime check.

1. Given a required runtime or platform recipe is missing, when the contributor starts a full task Review, then the runner reports every known prerequisite blocker in one pass, exits blocked, and launches no validation checks.
2. Given the same files, recipes, and environment meet the prerequisites, when Review runs, then it executes the current profile with the original commands, required output, and evidence rules. Preflight readiness alone cannot be used to pass Review or Done.
3. Given the contributor only wants to inspect readiness, when they call the read-only preflight, then they can see blockers and the planned check inventory without executing validation or writing a successful report.

### User Story 2 - Find the right instructions at the start of a task (P1)

A contributor or coding agent opens the root guide and sees the repository-wide obligations and the shortest path to additional rules for their task.

1. Given a normal engine, tooling, bug, or documentation task, when the contributor reads the root guide, then they can find the applicable workflow, approvals, validation criteria, and Swift rules without loading full Studio-specific instructions.
2. Given a Studio, GPU, platform, or toolchain task, when the contributor follows the relevant guide, then all applicable current requirements remain available at a stable maintained path. This includes Studio proposals and rendered verification, Windows and SwiftPM cache constraints, and GPU test evidence.

### User Story 3 - Read diagnostics without loading a verbose log (P1)

A contributor or coding agent can ask for a compact view of a retained check log. Review status output tells them where to find the report and how to inspect a failing check.

1. Given a retained build log contains early file-and-line errors and a large compiler invocation later, when the contributor requests diagnostics for that check, then the response includes useful diagnostic lines and a pointer to the full retained log within its stated output budget.
2. Given a check emits malformed text, very long lines, or no recognized diagnostic, when the contributor requests a preview, then they receive safe bounded output and a truncation indication when applicable, or an actionable reason why the preview is unavailable.
3. Given a check has a recorded log, when a preview is generated or cannot be generated, then the original output, hash, and validation status used by Review are preserved. Sensitive security logs stay out of automatic previews.

### Edge Cases

- A check can be selected and runnable at preflight but fail later because the device, compiler, or external recipe rejects execution. This remains a real Review failure or blocker according to the existing runner.
- Executable resolution must use the effective working directory, environment, and normal platform lookup semantics. Ambiguous probe results stay subject to execution instead of becoming a new blocker.
- Generated files that can only exist after another selected check runs are not preflight requirements.
- The working tree may change during Review or a previously retained report may already exist. Existing snapshot and freshness verification still applies. A blocked preflight cannot overwrite or authenticate a retained Review report.
- The requested log may be absent, altered, tied to another check, or point outside the intended retained-log scope. Report this without treating the preview as validation evidence.

## Requirements

### Functional Requirements

- **FR-001**: Derive preflight and full Review from the same existing check-selection logic. Before a complete task Review executes, check the selected profile for explicit `blocked` entries and conclusively unavailable prerequisites visible without launching validation. Surface all actionable blockers with check IDs. Expose a standalone read-only check for the same task and recipes. Unsupported platform or runtime behavior that can only be verified by executing a recipe is still verified by the original check.
- **FR-002**: Preserve selection, command arguments, timeouts, environment, output assertions, report integrity, approved revision verification, TDD, mandatory CI mapping and independent review. Changes apply to complete task Review through the existing `run` and Spec Kit entry points. Existing CI, hooks, publication and quick-profile semantics are retained. The successful preflight path does not satisfy `verify` or `done` on its own.
- **FR-003**: Make `AGENTS.md` a short entry point with the mandatory cross-cutting rules and links to the existing authoritative guides. Move only detailed requirements that apply to specific work into linked maintained guidance. Preserve applicable nested entry points and repair links to relocated headings. Preserve user-facing and runtime validation obligations.
- **FR-004**: Provide a check-scoped log preview from retained validation results. Include the check outcome, original log location, compact diagnostic lines where available, and truncation metadata. Cap the entire emitted preview at 4 KiB UTF-8 by default, including metadata. Enforce the budget on multi-byte text and unusually long lines. Prefer useful compiler/test diagnostics and provide a bounded fallback when no diagnostic matches. Keep full raw logs and digests for existing evidence consumers. Do not copy secret-scan content or unbounded command lines into the automatic Review summary.
- **FR-005**: Record comparable before/after evidence for elapsed time until a known Review blocker, successful-profile equivalence, root-guide size, and representative log-preview size. Separate measured results from historical replay and estimated token counts.

### Key Entities

- **Profile and prerequisites**: The selected checks, their commands and required conditions, and any conclusive blockers visible before a Review starts.
- **Validation report and retained log**: Existing review evidence. The preview is a view of one check's log, with no evidentiary status of its own.

## Success Criteria

### Measurable Outcomes

- **SC-001**: A controlled blocked Review fixture executes zero validation commands and reports the missing prerequisites before any simulated long-running check. Measure the baseline and new time to blocker using identical inputs. Also show that a ready fixture still runs every required check and verifies normally.
- **SC-002**: The root `AGENTS.md` is at most 2,000 estimated `o200k_base` tokens, compared using identical counting methods against the baseline. Each moved obligation has a discoverable home and scope.
- **SC-003**: Bounded previews for the same representative logs used for the baseline stay within the default budget and retain actionable check or file-and-line diagnostics. Report the estimated tokens saved relative to the original 40-line tail for each sample. Include at least one one-line or multibyte boundary test.
- **SC-004**: Existing mandatory check selection remains equivalent and the full applicable contribution workflow suite passes. Measure the added preflight latency on a ready fixture and report host-dependent checks actually exercised.

## Assumptions

- The contributor runs the validation CLI on the existing supported Python hosts. Platform evidence still follows the repository's existing recipes and policies.
- The first iteration addresses known blockers, root instruction cost, and check-log previews. Actual Codex session quota savings depend on work patterns and require a later matched session sample.
- Baseline data comes from the current revision, retained Review reports, and explicitly labeled controlled fixtures. No historical time savings are counted as a new completed run.

## AdaEngine Design

- **Ownership**: Contributor validation runner and its CLI, the root agent entry point, and the maintainer's contributor validation guide. The durable workflow design will describe the new Review gate and the relationship between diagnostics and evidence.
- **Decision**: Move prerequisite discovery before expensive checks and use a shared inventory so preflight cannot weaken final validation. Checking only during the existing sequential run delays known blockers, while treating readiness as a passing check would lower the evidence requirement.
- **Decision**: Make detailed logs available through a bounded, explicit check preview. Preserve the existing raw file for analysis and review. A tail limited only by line count can still include enormous compiler invocations and miss the actual failure.
- **User documentation**: Extend `Documentation/ContributorValidation.md` for contributors. Link the new usage from `Documentation/SpecKit.md`. Document how to preflight a task with the same recipes as Review and how to request a bounded preview from a retained report. Exercise the examples against the production CLI with representative fixtures, validate links, and review the retained evidence. No Studio runtime or generated DocC content is involved in this contributor CLI guide.
