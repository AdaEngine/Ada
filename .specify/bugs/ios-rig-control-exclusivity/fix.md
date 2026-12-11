# Fix

Capture playback inputs before the optional's modifying access. Keep the existing in-place sample call, transition math, and nil handling. No API or UI behavior change. The simulator build is the compile-time regression check; no new behavioral test is warranted for exclusivity syntax alone.

Follow-up scope authorized by the user: the iOS build then exposed a separate compile-time ownership error in EditorStudioPluginPicker.swift. Store the noncopyable mutex in a copyable, Sendable owning reference so the coordinator callback and caller share one locked result. Preserve the existing read limit, error precedence, security scope and cleanup. The iOS build is the compile-time check for both fixes.
