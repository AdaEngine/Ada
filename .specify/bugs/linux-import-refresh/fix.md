# Release the Linux refresh pipes after end of file

- **Slug**: linux-import-refresh
- **Fixed**: 2026-12-26
- **Assessment**: [Reproduction and diagnosis](assessment.md)
- **Status**: applied

## Diagnosis

Tracing a short read showed the child exit, its termination task join, an empty stderr result and 26 bytes of stdout. The second readability notification for stdout never arrived. Studio was still waiting for the end of that stream. On repeated successful runs the reading descriptors remained open.

## Changes

[SwiftTooling.swift](../../../Editor/Sources/AdaEditor/Tooling/SwiftTooling.swift) drains each Linux stream through Dispatch I/O. It forwards data in order on a serial queue for that stream and closes the file handle in the channel cleanup handler, before completing the async stream. The reader starts with a low water mark of one byte and bounds a single delivery at 64 KiB. It uses the existing capture and output handling.

The launch helper unblocks SIGTERM on the launching Linux thread only for the synchronous call to `Process.run`. It restores the calling thread's original mask on success or error before the actor can suspend. Otherwise a command launched from a Swift worker can inherit a blocked termination signal and run to completion after the refresh is cancelled.

The process remains owned by the runner until it has terminated and both streams have finished. The working directory, arguments, inherited environment, supervision and source control settings have the same behavior. macOS retains its existing reader. Windows uses a different process runner.

## Regression tests

[EditorImportRefreshTests.swift](../../../Editor/Tests/AdaEditorTests/EditorImportRefreshTests.swift) checks the exact two descriptors inherited by a child, repeats 32 short commands, cancels after first output and drains both streams beyond the pipe buffer while retaining only the requested tail. The tests run on Linux, where the failing callback behavior and descriptor identities are available.
