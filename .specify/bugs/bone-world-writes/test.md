# Hierarchy regression verification

- **Result**: verified

The focused Windows reproduction ran against the original implementation, then the fix. With 27 simultaneously animated nodes, the change journal reported 54 GlobalTransform writes before and 27 after. The test checks final transforms as well. A second red test exposed stale world matrices when running a saved standalone scheduler after adding ChildTransformSystem to the world. The scheduler identity fix passed that test and the other hierarchy cases.

The local Swift 6.3.1 debug test executable passed the selection of 311 tests in 47 suites covering ECS, transforms, math, skeletal animation and model playback. The opt-in batchedTraversalCost benchmark was skipped in this selection. Tests include reparenting, missing transforms between nodes, standalone and combined scheduling, and signed nonuniform scales.

A separate 40-instance probe recorded 2,010 and 1,040 global writes per frame respectively over 60 updates after 12 warm-up frames.

## Scope of verification

Reproduction and direct local checks only. The contribution runner rejected green bookkeeping after a concurrent unrelated assessment appeared in the same worktree. No files belonging to that task were changed here. The full cross-platform review and done gates remain unverified.
