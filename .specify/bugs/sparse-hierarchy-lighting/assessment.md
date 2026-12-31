# Avoid processing unchanged hierarchies and redundant lighting work

- **Result**: in-contract

## Reproduction

Run the release hierarchy workload after warming up a world containing 4,000
trees of 68 nodes. Moving 670 local transforms in ten trees schedules every
group of trees in the cached traversal. A prior paired run on a Ryzen 9 7900X
averaged 0.514 ms per complete step against Bevy's 0.252 ms. Measure the same
two systems headlessly and also check the half-active and fully active cases.

Run the 3D effect benchmark on Vulkan with 400 spheres at 1920 × 1080.
Measure geometry with local lights, bilateral AO, and the SSR composite
separately. The shader repeats normal, depth and projection work within
bounded sampling loops. Profile the hardware ray-query path separately with
the moving and paused Solari comparison scene. Inspect which cache and
denoiser actually execute before attributing the cost.

## Constraints

Keep ECS change ticks, query order, scheduler access and journals intact.
Do not retain raw row pointers between calls. If the set of possible writes
cannot be bounded safely, use the existing full traversal. Preserve descendant
propagation, manual globals, migration, reparenting and invalid graph behavior.

Preserve renderer settings, samples, ray lengths, bounces, resolutions, shadow
maps, filters and exposure. Compare frames and GPU timestamps on the same
backend. A runtime silently disabling an effect is a failure, even if it is
faster. These are fixes to work performed by existing paths. No new public
API, user setting, or rendering feature is required.
