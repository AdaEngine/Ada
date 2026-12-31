# Repeated geometry extraction when bone updates exceed the change ring

- **Result**: in-contract

A scene with 2,000 independently animated rigs can publish over 50,000 global transforms in one frame. A reader that needs individual IDs correctly loses the history after 32,768 writes. But the pose-only extractor reads every current pose and transform anyway. It only needs to know whether any other component or membership has changed. Losing the ID stream makes the extractor rebuild unchanged geometry every frame. In an instrumented Windows Release run this stage averaged 8.7 ms at 2,000 rigs.

Keep the bounded ID stream and its cursor semantics. Retain the latest revision per observed component so changes of unrelated types and membership edits remain detectable even when their individual events have left the ring. Invalidate conservatively on untracked access and world resets. Exercise overflow, mixed component writes, membership changes and unchanged geometry without changing public APIs, animation fidelity or scene settings.
