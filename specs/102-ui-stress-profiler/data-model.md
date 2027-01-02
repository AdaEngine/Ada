# Data model

A workspace has two independently seeded buffers, token ranges, 600 project entries,
24 messages and pane state. Each case starts from the same generated input. One step
updates its action counter and the associated UI state. Cursor positions are zero-based.
Viewport and zoom follow bounded triangular cycles. Chat grows within a run.

Each sample stores elapsed nanoseconds and a positive iteration count. A case owns
its samples and checks. Each paired run identifies the source, renderer and run order.
The report preserves validity and timing separately for each case.
