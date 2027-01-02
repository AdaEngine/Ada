# Implementation plan for AdaUI performance

[Approved specification](spec.md) · 2027-01-01 · Windows 11 x64

## Summary

Preserve the pre-change binary, assets, raw results and captures. Profile the real process,
distinguishing mount, warm-up, state handling, layout, tessellation and submission. Measure
shared environment propagation on the original screen before modifying its composition.
Use the existing keyed lazy stack with equatable inputs for actual editor and tree rows.
Keep caret changes local using the existing mounted paint or state path. Leave full refresh
on the root update path. Avoid comparing closures or changing the rendering backend.

## Technical context and ownership

Swift 6.3.1, the root Swift package, AdaUI nodes, AdaUtils environment comparison and
Benchmarks/RealisticUI/Sources. Account for the implicit node-local view proxy separately
when an inherited environment is equivalent. Check actual values when hashes collide and
keep the current node proxy, observation subscriptions and invalidation on real changes.
Use the existing row equality API with immutable visual inputs, including text, spans,
caret, size, gutter and selection. Keep the existing clipping, draw order and input targets.
Keep original files, binary and new results separate in ignored local output.

## Constitution check

Revision 1 is approved. No new platform dependencies, public APIs, Studio work or backend
changes. Use the existing ownership boundaries and normal invalidation for uncertain input.
Restore any changed pixels or confirmed regressions before accepting an optimization.

## Project structure and validation

Record Red, Green and Refactor in the contribution runner. Exercise actual mounted propagation
with different values under equal fingerprints and unchanged inputs. Check cursor and scroll
on the real GPU outside timing, including cycle boundaries. Run focused and owning Swift tests,
existing benchmark tests, lint, contributor checks, convergence and independent review.
Run the original and revised release cases on the same GPU in isolation, report milliseconds,
spread, checks, two opposite-order pairs, and matched chat. Compare visual data with the original
nine images, including popup, both panes and zoom. Treat hover as diagnostic.

Update Sources/AdaEngine/AdaEngine.docc/Articles/Developers/RealisticUIBenchmark.md for
developers comparing engine and composition gains. Verify the AdaEngine.md topic and
Benchmarks/README.md link, the single-case and suite commands, DocC output and guide checker.
Report platforms or adapters unavailable here. Do not equate an intermediate gain with parity.

## Continuing engine work after the first milestone

Use the composed screen from T005 unchanged as the new control. Attribute gains by also
rebuilding the original screen from the saved sources. Focus on the measured command
queue, layer traversal, environmental updates, layout and text costs. Keep recorded
content immutable across pending frames. Let the existing tessellator validate the layer
revision and inherited clips before skipping the body. Public snapshots still expand
the same drawing commands in the same order. Keep the existing frame retirement path
and GPUI binaries. Bound reuse to live content and avoid assumptions about view equality.

Add regression coverage in the owning test targets before behavioral changes. Check
nested layers, inherited clipping, re-recording, text attributes and layout proposals.
Use separate timing probes only to identify costs, then repeat uninstrumented suites,
matched text, phase and pixel comparisons, documentation and contribution checks.

The follow-up profile found hundreds of separate texture changes in a frame. Within
an AdaUI render item, allow the tessellator's existing vertex texture indices to select
up to four images or font atlases. Reuse the text shader's distance and outline math.
Retain primitive order, clips, index ranges, buffer retirement, render passes and one
submission per original draw. Keep the ordinary path for other devices, larger sets
and externally supplied data. Test against the existing per-run path on Vulkan and
run the serialized GPU validation package. Keep the backend unchanged.

For root updates, measure storage discovery, environment propagation and text layout.
Use explicit evidence of unchanged inputs or a known built-in storage contract for
shortcuts. Recheck state and environment wrappers, observation, resizing and changes
to text or font, including public mutations and fallback cases.

### Remaining work on the measured costs

The Windows profile on the unchanged composition shows repeated creation and
destruction of standalone glyph buffers and repeated placement of identical text
when a plain fill changes. Track the inputs to at most the last recording of a
cacheable leaf. Validate the window, device, clip and each input before retaining
its geometry on a version change. Keep earlier frames immutable. Use the existing
device-scoped lease pool and completion contract for large independent streams.
Keep unsupported input on the regular tessellation path. Do not retain arbitrary
closures, effects or mutable layout managers to make this comparison.

Where profiling still identifies storage discovery, proxy assignment, conditional
identities or ordinary stack reconciliation, reduce type erasure and avoid rebuilding
known-equivalent metadata. Preserve direct state wrappers, custom reflection, structural
identity, dynamic content, reorders, measured children, transactions and dirty flags.
Exercise mounted leaves and stacks with fresh and changed values. Check the existing
list behavior on both screens. Verify raw inputs, command counts and output pixels
after each material change and repeat the serialized GPU suite.

Keep the fixed-composition release as the primary engine measurement. If trying a
further screen optimization, measure it separately. A row may obtain its available
width from the real parent proposal, while text, fonts, styling and content changes
remain explicit. Any such change must keep both workspaces and all actions intact,
including the root update path. Compare intermediate frames against both previously
captured variants. Preserve previous controls and account for update counts.

### Remaining CPU and submission work

Preserve the logical draws and frame protocol while reducing command dispatch in the
existing AdaUI renderer. In a retained leaf, adjacent rectangular slices can be batched
when no fragment can cross a differently ordered primitive. Keep full ordered index
ranges, scissor decisions and a conservative fallback for unsupported views, overlap,
unknown projections and different scale factors. Hardware clipping stays active. Verify
the pixel result on Windows against ungrouped commands, including fractional and changing
scissors, clipped labels, lines and an overlapping case. Count indices and GPU commands
separately. Also batch the lookup and indexing of consecutive glyphs that resolve to the
same atlas while keeping overflow, styles, opacity, path clipping and transforms intact.

Investigate the remaining text allocation and layout costs. Reuse immutable glyph metrics
only within the owning font and with bounded storage. Do not retain native handles past
their owners. Verify concurrent use, scalar and glyph index lookup, fallback, distinct
fonts and selections. Avoid extra placements only where measurements have the same
content, proposal or proven wrapping decisions and alignment. Preserve source ranges,
explicit invalidation, cursor selection and full Unicode behavior.

Trace scrolling and repeated root replacement on the mounted screen. Limit stable row
work only when proposals, previous content, row identity, layout inputs, size and
environment permit it. Maintain invalidation for dirty children, state, observation,
animations, moves, focus, geometry readers and dynamic sizes. Verify both visible and
retained rows, reorders, duplicate IDs and fallback behavior. Keep gains on both screens
separate and test in release before accepting a change.

### Remaining dispatch, layout and text costs

The count trace after T016 shows repeated image changes in retained strips and
per-frame costs from rebuilding shape and glyph buffers. Evaluate ordered image
runs that can use the current four sampler pairs per draw while covering more
than four images across draws. Keep image zero and remap positive indices in
the companion shader consistently with the CPU. Respect sampler changes, index
ranges, custom pipelines, unknown projections, missing textures and overlapping
content. Exercise native SAGA, preserve the current path for unsupported inputs,
and compare every readback with the unmodified controls. Do not change the
backend, the timing boundary or the number of submitted frames.

For updated layers, use profiling and regression tests to distinguish changed
clip boundaries, translated content, unchanged runs and local edits. Where useful,
reuse immutable layout or vertex data after proving equality of all relevant
attributes and geometry. Limit any new state to live inputs. Keep clipping,
fallback fonts, bidirectional layout, line wrapping, hit testing, changed text
and the lifetimes of in-flight buffers intact. If proof is expensive or unavailable,
continue to use the ordinary path. Do not key reuse on a model identity alone.

Measure the cost of building, laying out and drawing simple stacks and modifier
chains on screen updates and on actual new rows. Use measured interface contracts
for built-in types only. Preserve the existing observation and state model, animation,
explicit invalidation, environment and geometry changes. Test the mounted fallback
paths as well as the repeated input. The original, unchanged and revised compositions
remain separate controls. Run the longer diagnostic cycles independently of scoring
and verify component and frame counts with the existing protocol.

### Remaining work in retained and changing content

The fixed-screen and alternate composition traces separate the cost of updating
a view from that of preparing and submitting its draws. Keep one benchmark control
on the engine alone. Test candidate changes on the same fixtures, before scoring
any revised composition. Recheck the engine-only and composed versions at T011.

For a mostly retained frame the outstanding work is walking the draw lists,
preparing their buffers and bindings and encoding them in the existing UI pass.
Measure scheduler overhead, item creation, clipping, upload and device work
separately. Investigate sharing immutable slices, combining compatible primitives
and reducing redundant uploads. Every submitted frame still contains the original
geometry. Preserve the existing custom pipelines, device capabilities, cameras,
clip shapes, ordering, viewport, resources and ordered fallback. Keep each queued
frame valid during overlapping submissions. Check affected WESL assets in the
serialized SAGA runs. Use no new backend commands.

For changing frames inspect actual CPU samples for per-run text styling, glyph
lookup, wrapping, position, layout and drawing. Work where the cost originates
in AdaText and the AdaUI graph. Limit reuse to inputs known to be equivalent and
live. Verify Unicode, bidirectional runs, style boundaries, measurement changes,
state, dependencies, reused input handlers, animation and geometry. Check changes
against whole frames and the original editor actions including a full update.
Do not score diagnostic builds or compare unrelated actions as if they were equal.
