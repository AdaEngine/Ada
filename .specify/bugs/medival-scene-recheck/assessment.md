# Repeated scene checks in Medival Window Play

- **Result**: in-contract

At 2048 × 1400 on M3 Pro, repeat the Valley siege using T after launching
the desktop product. Completed frames fall below 60 FPS. Metal System Trace
and the engine stall probe show long intervals between submissions. The
model source system scans the same scene each tick, costing about 3.5 ms
in steady play even with no changes to imported models. This consumes over
one fifth of the frame budget. Preserve the existing source lifetime, live
editing, rendering and presentation contracts. Use tracked changes where
available and fall back to a full scan for uncertain history. Compare the
same siege and test source replacement, removal and invalidation.
