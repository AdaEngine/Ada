# AdaUI performance on the Realistic UI workload

**Work item** `103-adaui-performance` · **Revision** 1 · **Status** Draft for approval

Reduce the cost of interacting with a large editor on Windows until AdaUI matches or beats
the pinned GPUI reference for the same work. Keep the screen, actions and measurement
boundary in [Realistic UI](../102-ui-stress-profiler/spec.md) intact.

## Clarifications

### Session 2027-01-01

- The user chose the existing Windows comparison and requested optimization toward 1:1.
  The proposed target applies to each comparable action separately. Partial progress must
  be labelled with the remaining gap. A fast action cannot compensate for a slow one.

## User Scenarios & Testing

### User story 1 — Local updates (P1)

A developer sees the caret blink without rebuilding the entire visible editor. Scrolling
advances three lines, and typing updates text, popup and status together. Compare rendered
frames and checked state with the original, including caret on/off, changed text on an
existing row, the first scroll, the end of the buffer and the start of a new typing burst.
Keep the other editor and unrelated panels visually stable.

### User story 2 — Correct updates across the workspace (P1)

A user can navigate the tree, stream chat, hover targets, change the window size and zoom.
A full refresh still requests a complete update. Check all nine captures, phase boundaries,
row identity across reordering, clipping, wrapping, highlights, scroll marks and hit targets.
Reusing a row must never resurrect stale text, styling or input handlers.

### User story 3 — Trust the comparison (P1)

An engineer can tell how much the engine improved on the original screen and how much
comes from changing the AdaUI composition. Retain a runnable baseline and report those
effects separately whenever the screen implementation changes.

### Edge cases

Handle changed values with unchanged IDs, insertions and removals, repeated IDs where
supported, moves, empty lists, environment and scale changes, resize, zoom, state and
observation changes, and invalidation during a frame. Avoid retaining unbounded history
as the viewport moves. Respect clipping, draw order, resource lifetimes and multiple views.

## Requirements

### Functional requirements

- **FR-001** Profile the optimized build with the original workload. Identify repeated work
  in the measured action separately from initial mounting. Keep diagnostic runs out of scores.
- **FR-002** Remove redundant work in shared AdaUI paths where equivalence is demonstrable.
  Preserve normal updates whenever current inputs or dependencies are uncertain. A stable
  ID alone cannot establish equal content. Preserve public behavior, focus, state, observation,
  layout, accessibility, input routing and rendering. Test using actual mounted content.
- **FR-003** The AdaUI example may express local changes at their true scope using standard
  views and explicit values. Preserve genuine text and rows, syntax highlighting, two distinct
  buffers, icons, menus, seeded data and all action semantics. No pre-rendered scenes, hidden
  work outside the timer, fewer draws, case-specific engine shortcuts or alternate renderers.
- **FR-004** Keep the original GPUI checkout and runner protocol unchanged. Keep both release
  executables and raw evidence for before/after comparison. Run all nine cases sequentially
  in two opposite-order pairs on the same PC and GPU, with 20 samples per case after warm-up.
  Use the median of sample means in ms/action, including submission. Record spread, counts,
  phase coverage, workload differences, visual checks and the remaining gap per case.
- **FR-005** Compare chat on identical word schedules. Report hover separately while redraw
  counts differ. Disclose mismatched actions and any skipped work. Report regressions and
  retest apparent regressions in isolation. Keep displayed FPS and latency outside this claim.

### Key entities

A baseline is the preserved original release and fixtures. An engine-only result uses the
original screen with the changed engine. A composed result also uses a revised AdaUI screen.
A comparable pair has matching semantics and valid measurements for both implementations.

## Success Criteria

- **SC-001** All nine actions pass the original content, geometry and submission checks.
  Compare GPU readbacks with the same-machine originals and investigate any pixel change.
  Confirm the unchanged controls, real input delivery and retained state in focused tests.
- **SC-002** The initial milestone is at least twofold faster caret blinking and scrolling
  against the AdaUI baseline in two repeated measurements. Confirm that blinking no longer
  rebuilds the visible row list. Repeat any slowdown over 10% in another case and resolve
  confirmed regressions before accepting an optimization.
- **SC-003** The parity target is AdaUI time divided by GPUI time at or below 1.00 for
  each comparable action in both pairs, including matched chat. Publish the exact ratios,
  even where the target is missed. Do not mark the overall goal reached on the strength
  of an intermediate milestone or unmeasured scenarios.
- **SC-004** Performance and rendering checks can be repeated from the existing guide and
  retained raw runs. Code changes have behavioral regression tests and independent review.

## Assumptions

Windows 11 and the RTX 4070 are the measurement environment. Background noise and the
D3D11 and SAGA Vulkan queues limit generalization. This is a simulated editor. Public
API changes, Studio changes, new dependencies and changes to GPU backends are out of scope.

## AdaEngine Design

The hot path includes section invalidation and rebuilding visible rows even on a caret blink.
Keep the existing [paint-only contract](../../Documentation/Designs/adaui-paint-only-updates.md)
and [buffer lifetimes](../../Documentation/Designs/adaui-transient-geometry-buffers.md).
Prefer scoped updates and bounded reuse with explicit validity over arbitrary closure
comparison or global memoization. Shared performance changes belong to AdaUI and, where
profiling justifies it, its existing environment and text helpers in AdaUtils and AdaText.
Keep benchmark composition in Benchmarks/RealisticUI. Preserve platform-neutral behavior
and validate affected package tests and real Windows rendering. Return for review if
the work requires a new public contract or different benchmark semantics.

Update `Sources/AdaEngine/AdaEngine.docc/Articles/Developers/RealisticUIBenchmark.md` for
contributors comparing the original and revised versions. Retain discoverability through
`Sources/AdaEngine/AdaEngine.docc/AdaEngine.md` and `Benchmarks/README.md`. Verify the
single-case and suite examples, navigation, DocC generation and the guide checker.
