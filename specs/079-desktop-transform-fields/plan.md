# Implementation plan for desktop scene Transform fields

## Scope and ownership

The desktop Scene Inspector owns Transform row presentation. Select the appearance only for native desktop Position, Rotation and Scale. Keep component cards, axis identifiers, edit context and terrain callbacks on their existing paths. A single AdaUI layout will measure the available width and delegate placement to GridLayout so the same field nodes move between rows during resize.

Extend EditorNumericField's inset-badge presentation with desktop metrics and share its bundled monospace font with the mobile presentation. The desktop variant uses a 32-point field, a compact inset badge and an existing elevated editor surface. The action and focus states remain owned by EditorNumericField. Live Play snapshots carry optional structured axis strings and continue to provide their existing text summary. The desktop inspector displays those values in disabled fields, including nonfinite values from the live world. Validation messages take measured space below the offending field so they remain visible when axes wrap.

## Verification

Add production-path Inspector tests that check axes in the open Transform card at 420, 300 and 220 points, retain the focused field and its draft across resize, and commit only the edited axis. Check live Play read-only fields with a real world entity. Use the existing inspector refresh and numeric editing tests to cover preview, scrolling and input. Record the initial geometric failure and the successful suite in Ada TDD.

Capture the rendered macOS inspector at the three approved widths and show idle, focused and read-only views. Exercise the same native inspector paths on any other available desktop host. Report platform boundaries and keep the shared checkout's unrelated sources out of isolated builds.

## Documentation

Update StudioInspectorGroups in the existing DocC navigation and rebuild the offline catalog. Document keyboard entry, the visible axes and width-driven wrapping. Verify guide links and offline content using the repository scripts.
