# AdaScript native control flow, typed calls and inlining

**Work item** `101-adascript-llvm-flow` · Improvement to [100](../100-adascript-llvm-types/spec.md) · 2027-01-01 · Proposed for review

A gameplay author should be able to move an entire calculation with decisions, repetition and helper calls into LLVM. The compiler must keep the same results, execution limits and error behavior as ordinary native AdaScript. The experiment must separate gains from typed execution and gains from inlining.

## User Scenarios & Testing

### 1. Run a small movement system (P1)

```adascript
func stepValue(value: Int, boosted: Bool) -> Int {
    if (boosted) { return value + 2; }
    else { return value + 1; }
}

func advanceTicks(start: Int, ticks: Int) -> Int {
    var value = start;
    var i = 0;
    while (i < ticks) {
        value = stepValue(value, i == 0);
        i = i + 1;
    }
    return value;
}
```

All native builds return 10 for `advanceTicks(10, 0)`, 12 for one tick and 14 for three ticks. A caller defined before its helper works identically. The new LLVM build must execute the loop and the call on scalar values. A scheduled world calls the same rule for every actor with varying inputs.

### 2. Traverse an integer range (P1)

```adascript
func sumUntil(start: Int, endValue: Int, stop: Int) -> Int {
    var total = 0;
    for (var i in start...endValue) {
        if (i == stop) { break; }
        if (i == 0) { continue; }
        total = total + i;
    }
    return total;
}
```

With a working native allocator, `sumUntil(3, -2, -1)` returns 6. With equal bounds and a different stop, a closed range visits once and the half-open equivalent visits zero times. Running out of space yields the same error and budget as ordinary C11.

### 3. Check what the optimizer did (P2)

A compiler contributor builds the same source with automatic inlining and with it disabled. Selection reports distinguish an inlined helper, a retained typed call and an unproved function left on ordinary AOT. The contributor can check the corresponding generated code and the final machine instructions. Exported helpers remain independently callable in both modes.

### Edge cases

- Empty loops, nested loops, early return, an omitted else, chains of conditions, branch-local shadowing, and a local assigned on one or both incoming paths.
- A zero or exhausted budget at entry, the first or terminal loop test, a nested argument, or an inlined call. An infinite loop must stop at the reference limit.
- Decreasing and equal bounds, extreme signed endpoints, the full-width span and range allocation failure. Evaluate both endpoints once in order.
- A call on a branch that is never taken, repeated use of one argument, several returns in a helper, forward references, mutual recursion and a direct call with an incompatible argument kind.
- Invalid source, invalid control-flow records and failed builds preserve diagnostics and previously published artifacts.

## Requirements

### Functional requirements

**FR-01. Backend and type contract.** Retain ordinary C11 as default. Extend `typed-llvm` and `typed-c` using one verified representation and the same eligibility rules. Preserve all [100 scalar operations](../100-adascript-llvm-types/spec.md), including exact native argument kinds, mixed arithmetic, wrapping integers, binary64 and Boolean behavior. No new syntax or annotations. The VM, public ABI 4, contracts 1 and lifetime checks including Off stay unchanged.

**FR-02. Conditional flow.** Support nested `if`, optional `else`, `else if` and early scalar returns. Evaluate the condition once and execute only the chosen arm. Preserve native truth tests for Bool, Int and Float and the existing evaluation of both operands of Boolean operators. Track declarations through lexical scopes, including reused slots. Every reachable read must have an initialized value of one proven type on all incoming paths. Every reachable function exit returns the same scalar kind. An unproved merge or fallthrough excludes the whole function.

**FR-03. Loops.** Support nested `while` and single-variable `for` over direct integer `..<` and `...` ranges, loop-carried scalar assignments, nearest-loop `break` and `continue`, and returns inside loops. Preserve the zero-iteration value, the last executed assignment and the correct continuation for each jump. Follow the [range runtime](../../Sources/gravity-lang/src/shared/gravity_aot_objects.h) in both directions. Preserve its allocation, alignment, failure, iteration order and full-width limit. Collection, host and ECS iterators remain ordinary.

**FR-04. Typed calls.** Select direct positional calls between resolved synchronous top-level scalar functions in the same compiled module. Preserve 100's parameter restrictions. Use declaration identity, independent of source order. Prove exact argument and result kinds. Evaluate each argument once, left to right, before entering the callee. A selected call passes unboxed scalars through a private signature and returns a scalar without the public tagged dispatch. Preserve a callable checked export for each helper. Recursion cycles and dependencies on unproved callees stay ordinary. Existing compilation errors remain errors.

**FR-05. Inlining.** Offer `--inline auto` (default for typed modes) and `--inline off` for both typed generators. Automatic inlining uses one deterministic, bounded policy for small acyclic helpers. Document the size and growth limits and report the decision per call site. At least the example helper must inline inside the example loop. A large helper or a loop-containing helper must remain a direct typed call. Preserve argument evaluation, distinct locals per invocation, nested returns and the logical call limits. Off must retain an actual typed call through native optimization for the measured changing-input workload. Measure the effect using the same target, flags and sources. Do not equate an inline hint with evidence that a call disappeared.

**FR-06. Execution context.** Follow the existing [native emitter](../../Sources/gravity-lang/src/compiler/gravity_aot.c) and [runtime](../../Sources/gravity-lang/src/shared/gravity_aot_runtime.h). Each logical call checks depth before spending entry fuel. Each attempted loop test or iterator advance charges once, including a terminal test. Break and return do not add a terminal test. Preserve first error, source sites, callback restoration, remaining fuel, depth, metadata, allocation behavior and cleanup on every exit. Keep public validation and unusual-value fallback before typed execution. Never restart a function on its generic path after typed execution starts.

**FR-07. Verification and observability.** Check type agreement, definite assignment, valid branch targets, legal loop exits, terminators, call identities and signatures before emission. Reject malformed internal records before publication. Report selected functions, fallback reasons, call targets and inline decisions in the native build artifacts. Distinguish an ineligible body from an unsupported build. Retain mode compatibility, ordinary diagnostics and archive preservation.

**FR-08. Before and after.** Freeze and run the previous compiler on the new workload before any compiler edit. Keep the executable, source snapshot, prepared inputs, driver, flags, selection reports, machine settings and samples. Compare post-change builds on identical inputs, with correctness checks outside timing. Publish regressions and inconclusive differences.

### Key entities

A **basic block** represents an ordered sequence with an explicit exit. A **local definition** associates a declaration with a scalar value on a path. A **call site** records a resolved target, ordered arguments, location, return kind and inline decision. A **logical invocation** owns an entry charge and a depth lifetime even when its instructions are embedded in its caller.

## Success Criteria

### Measurable outcomes

1. Execute both examples through real native source preparation and exported functions. Compare ordinary C11, typed C11 and LLVM with inlining on and off over at least 10,000 deterministic cases with independent expected results. Include Int, Float and Bool, mixed expressions, branches, nested loops, early exits and a chain of typed calls. Retain the 098 and 100 arithmetic and lifetime regression coverage.
2. Check exact context parity around fuel and depth thresholds, untaken branches, nested calls, invalid tags, range allocation failures and extreme bounds. For `advanceTicks(10, 3)`, a successful ordinary call with enough depth spends eight ticks (one entry, four tests, three helper entries). With seven ticks it fails on the last test. Both typed modes must match down to the remaining budget and error. Verify that only lifetime failures can acquire a missing lifetime site.
3. Prove selection and inlining with reports, generated bodies and disassembly. Include renamed and reordered functions, a retained larger call, a generic-only control, invalid records, and a previously valid archive surviving a failed build. Verify the default output and run the original straight-line scalar workload as a regression control.
4. Before compiler edits, run the current 100 ordinary and LLVM builds. For the main comparison use A frozen LLVM, B new LLVM with inlining off, C new LLVM with automatic inlining and D new typed C11 with automatic inlining. Check the post-change ordinary build separately. Also exercise typed C11 with inlining off for correctness. Compare B/A for typed control flow and calls, C/B for inlining, C/A for total change and C/D for generator choice.
5. Use at least 12 paired process blocks per workload with balanced positions and predecessor order. Measure a changing-input call test (100 timed batches of 100,000 calls after warm-up) and scheduled AdaEngine world updates with 120 and 512 actors (120 warm-ups and 1,000 timed updates per process). Exercise a real branch, a varying number of loop iterations and a helper call inside the loop. Validate all inputs and outputs including warm-ups, component changes and region teardown. Preserve the old world driver and expected scores where possible. Measure CPU updates without rendering.
6. Publish raw data, paired median and p95 time changes in absolute units and percent, paired 95% bootstrap intervals, build time, text size, coverage, toolchain, flags and any deviations. Treat intervals spanning zero as inconclusive. No minimum speedup is required. Treat a faster microbenchmark separately from a whole-world result.

## Assumptions

The experimental target remains Windows x86-64 MSVC archives. The first release handles scalar helper functions. Ordinary code still owns the public module boundary, scheduler, queries, component access, collection iteration and runtime services. Direct ECS storage access, new numeric operations, recursion specialization, async, generics, user inline annotations, changes to ARC or lifetime rules, other targets and a switch of default backend are separate decisions.

## AdaEngine Design

### Ownership and tradeoffs

[Gravity's typed compiler](../../Sources/gravity-lang/src/compiler/gravity_aot_typed.h) owns proof over resolved declarations, control flow and the module call graph. The [archive builder](../../Sources/gravity-lang/tools/aot_build.py) verifies the shared representation and produces scalar C11 and direct LLVM. Control flow and calls need access to the existing execution context. Keep that access private to native compilation and preserve the public module interface. Preserve the context-free fast path for 100 computations where possible. Explicitly model control transfers and logical entry and exit effects so that optimizer choices cannot change errors, charges or results.

[100 measured](../100-adascript-llvm-types/comparison.md) faster arithmetic and small, variable effects on scheduled updates. Moving the actor's iterative calculation into one eligible function increases the fraction of a frame that can use the typed backend. The off control separates that effect from removal of internal call instructions. Keeping the public boundary and workload fixed makes changes attributable. No changes to the scheduler or language syntax are needed.

### Documentation

Expand [Native AdaScript](../../Sources/AdaScripting/AdaScripting.docc/Guides/NativeAOT.md) for gameplay authors and compiler contributors. Retain its [Topics entry](../../Sources/AdaScripting/AdaScripting.docc/AdaScripting.md). Run both examples and explain their exact budget and allocator needs, supported loops and calls, exclusions, inline controls, report interpretation and benchmark limits. Include replay instructions in the [benchmark guide](../../Benchmarks/AdaScriptTypedIR/README.md). Check DocC links, run `python scripts/check-docc-guides.py`, refresh affected Studio offline entries and run `python Editor/scripts/update-offline-documentation.py --check`.
