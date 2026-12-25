# Implementation Plan for Autonomous Playground Testing

## Summary

Deliver timed keyboard scenarios and typed assertions in the isolated Play preview first, then add pointer, touch and fixed ticks, then run saved AdaScript tests locally. Preserve desktop tool and test behavior. Each phase has a separate TDD and runtime validation step.

## Technical Context

WebUI uses the existing JavaScript tool authorization and cross-origin Preview transport. AdaWebPlayer uses Swift 6.2 language mode and WASI. Reuse the fixed Player and world access boundaries. Add a negotiated tool contract revision for capable grouped hosts and register equivalent flat actions for supported BYOK and local routes. The existing hosted catalog versions keep their definitions.

## Constitution Check

- The English specification has explicit user approval recorded against its hash.
- The feature changes assistant actions and reports through the existing conversation UI. It introduces no new visual controls.
- Use task-owned files, Swift Testing or the existing WebUI test runner, isolated browser fixtures, stage validation and a final independent review. Name missing prerequisites separately.

## Delivery order

1. Isolate a fresh preview, bind document, scene, revision and conversation, execute timed keyboard steps and fetch synchronized typed state, diagnostics and optional frames. Compare assertions in the host and verify a deliberately broken and restored side-scroller revision using the same scenario.
2. Extend the production input route for mouse movement, clicks and touch. Expose acknowledged fixed simulation ticks and align completed frame evidence with game updates. Verify both input routes and stable state from repeated runs.
3. Use a cancellable browser-local test execution context with the existing test discovery and reports. Bridge scheduler steps cooperatively and verify existing TestWorld helpers and filtered/failing runs. Recheck native behavior.

## Documentation and verification

Update Studio Web, its existing DocC navigation and the offline browser guide. Run the article example against the real browser Player, DocC guide links and offline documentation verification. Run focused WebUI, Swift and exported Player checks with deterministic fixture providers. Run convergence and independent review after all stages and record exact environment coverage.
