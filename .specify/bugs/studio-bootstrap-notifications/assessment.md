# Bug Assessment — Duplicate and misleading SwiftPM startup errors

- **Slug**: studio-bootstrap-notifications
- **Created**: 2026-12-22
- **Source**: user screenshot and pasted text
- **Verdict**: valid
- **Severity**: medium
- **Result**: in-contract

## Report

The user sees two Project operation failed notifications when Studio opens Storm Pass. One says Workspace bootstrap failed. The other starts with a Yams cache warning.

## Symptom

One failed preparation can produce two notifications. The useful diagnostic can be missing from both, even when the scene still renders. The editor should report the failed step once and keep the full log available.

## Reproduction

1. Open a Swift project in desktop Studio with a failing dependency resolution or indexing build. Retain the output from that command.
2. Observe the failed progress event, then the completion of the same workspace operation.
3. Compare the notifications with the first actionable error in the full output. A cache warning alone does not establish that resolution failed.

On this Windows machine, the isolated Updated copy started at 16:24 local time and created its local Yams repository at 16:24:31. Its project name matches the live project. The exact terminal diagnostic from the pictured run is unavailable. Git rejected all 11 matching shared SwiftPM cache directories as repositories. The shared Yams directory contained only FETCH_HEAD. Both local project checkouts contained the pinned revision 3709e2865e029167c701fc5a8189560a0d855ddf.

In a separate reproduction, the default Windows toolchain failed with STL1000 in MSVC 14.52. The same project built successfully with MSVC 14.44. The current OpenStudio.cmd uses that environment and the live window reached Workspace Ready. See .build-tools/storm-pass/perf58/project9.log, project10.log and stormpass-live.jpg.

## Suspected Code Paths

- Editor/Sources/AdaEditor/Tooling/SwiftTooling.swift, bootstrap emits a terminal progress event and returns the command results.
- Editor/Sources/AdaEditor/UI/Editor/EditorViewModel+Operations.swift, handleWorkspaceProgress sets a generic failed state.
- Editor/Sources/AdaEditor/UI/Editor/EditorViewModel+Commands.swift, workspace completion writes the status again with raw process output. Indexing failure can temporarily transition through ready.
- Editor/Sources/AdaEditor/UI/Editor/EditorViewModel.swift, workspaceStatus.didSet reports each distinct failure outside a tracked activity.
- Editor/Sources/AdaEditor/UI/Editor/EditorViewModel+Notifications.swift, reportProjectError keeps the first 600 characters.

## Root Cause Hypothesis

High confidence in duplicate reporting and the damaged shared cache. The specific cause of the original failing command cannot be recovered from the cropped output. Repeated launches of fresh project copies require fresh resolution and expose the cache issue again.

## Proposed Remediation

Use the existing final command result as the single owner of terminal status for workspace bootstrap. Prefer the actual failed step and an actionable diagnostic, retaining full output. Keep progress updates and genuine errors for independent operations. Handle the shared cache separately from project data.

Files likely to change include EditorViewModel+Commands.swift, EditorViewModel+Operations.swift and the corresponding desktop Studio workspace tests.

Tests should cover an initial warning followed by failure, warning followed by success, indexing failure after successful resolution, cancellation, and two independent failed attempts.

## Risks & Considerations

Global text-based deduplication can hide legitimate failures. The shared package cache also serves unrelated projects. No cache entries or user assets were changed during assessment.

## Open Questions

The screenshot does not include the full output of the original command. The source of the missing cache contents is unknown.
