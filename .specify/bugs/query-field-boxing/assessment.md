# Avoid redundant per-property work in live AdaScript ECS queries

- **Result**: in-contract

A release frame with 120 animated agents spends about 24 ms inside one annotated update. Probing that system finds about 21,100 dynamic reads and 42,500 GSValue wrapper constructions per update. A live numeric read or write already has the VM value and only borrows a component for the query lease. The bridge redundantly constructs temporary reference types on every access. Reproduce this with a warmed query, a single view and repeated scalar arithmetic. Verify the number of wrappers stays bounded as the number of operations grows.

Keep script syntax, lookup precedence, diagnostics, mutation tracking, deadlines, ownership, collection, fallback delegates and ECS access checks intact. No changes to the game, update frequencies, exposed capabilities or scripting contract. Measure secondary costs in the VM and ECS before changing them. Check both isolated operations and whole-frame behavior in the same scene.
