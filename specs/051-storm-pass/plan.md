# Storm Pass implementation plan

**Scope** [Approved spec](spec.md), native showcase package in Showcases/StormPass. Swift 6.2 language, SwiftPM, AdaEngine, AdaRender, Math, Swift Testing. Windows Vulkan first, Metal on Mac hardware. No engine-wide defaults or new libraries.

1. Establish the standalone executable and timeline model. Test shot boundaries and timing summaries with the real executable target and Swift Testing. Record Red, Green and Refactor in the contribution runner.
2. Build the original valley as indexed terrain with a shared drainage field, filtered wet ground and strata, near rocks, atmosphere and moving cloud lighting. Use a showcase-only 3D render node before tone mapping. Compose above the ridge at 8 s.
3. Animate the six-wheel vehicle and its response to the same elevation samples. Shade wake, river reflections, fog and spray from route time. Inspect clearance and continuity at 24, 36 and 54 s and across the loop.
4. Use one timeline for window playback, Movie Maker, seek and profiling. Separate presented and offscreen timings. Validate against SC-003 to SC-005 with hardware and limits disclosed.
5. Publish Sources/AdaEngine/AdaEngine.docc/Articles/3D/StormPass.md, its AdaEngine.md topic, root and package READMEs. Build DocC, check links and run examples. Run GPU validation, release benchmarks, contribution review, convergence and independent review.

## Constitution check

Approved spec hash recorded. Native ownership, TDD, isolated scratch builds, asset provenance, documentation and evidence apply before and after design. No Studio UI. See [research](research.md), [model](data-model.md), [interface](contracts/cli.md) and [validation](quickstart.md).

## Contact revision

Preserve the 60 second route. Drive wind, visual range, wetness and hull reveal with the film clock. Use ground-attached tread relief along the actual wheel paths. Use a fixed indexed vessel with an opening, independently lit seam, depth-tested rain and wet surface changes. Reuse the existing weather texture, mist and reflection targets. Verify framing and look at the approved times, test the boundaries and compare three warmed presentations with the previous Windows rates. Extend the existing article, offline navigation and package usage examples.

## Revision 3

Keep the native passes and use the existing time and depth transforms. Vary the cliff profile along the valley and break up the repeating rock coordinates. Increase sheltered plant cover without covering wheel paths. Build a small indexed flock with individual glides and flaps. Seed mud particles at each wheel and project repeatable dirt patches using undeformed vehicle coordinates. Keep the wash and re-soiling schedule in the same frame as the rain. Verify the guide, CLI, timing and direct capture examples for all stages in the spec.
