# AdaScript typed IR and experimental LLVM emission

| Review item | Value |
| --- | --- |
| Work item | `098-adascript-typed-ir` |
| Created | 2027-01-01 |
| Status | Proposed for human review |
| Request | Try generating native code directly from typed AdaScript operations and compare it with the current Gravity AOT compiler. |

**Decision to make.** Does removing dynamic arithmetic from a small gameplay function help a whole game update? Once both generators know the types, does direct LLVM emission justify a second backend? Keep the current C11 default throughout the experiment.

## User Scenarios & Testing

### User story 1 — Run the same rule three ways (P1)

A gameplay author writes one ordinary AdaScript function. A compiler developer can build the same module with today's generator, a typed C11 generator, or a direct LLVM IR generator. The author needs no new annotation.

```adascript
func damage(attack: Int, armor: Int) -> Int {
    return attack - armor;
}
```

**Independent test.** Run each module through the existing native entry point. With `(20, 7)` expect `13`. With `(3, 5)` expect `-2`. Test a second function with different names and nested arithmetic. Inspect which functions actually used the requested generator.

- Given a valid input, the three builds agree on the result, metadata, consumed budget and final context state.
- Given a module containing both eligible arithmetic and a loop, only the eligible body switches generators. The loop retains its behavior.
- Given the usual Studio export, there is no new switch to set or dependency to install.

### User story 2 — Measure a real update (P1)

An engine developer wants to know whether a faster arithmetic rule matters when a system also reads and writes components.

**Independent test.** Run the same rule on changing data through the native call boundary and in a scheduled AdaEngine world. Compare the three builds against independent expected results, including per-frame component changes. A report names the fastest and slowest runs, distinguishes uncertainty from a measurable change, and shows what compilation cost each option adds.

### User story 3 — Diagnose a result (P2)

A compiler contributor can distinguish a rejected build, an unchanged function and a genuine typed result.

**Independent test.** Compile an eligible module, a module containing only unsupported bodies, and an invalid source. Inspect the selected functions, reasons for exclusion, compiler diagnostics and resulting artifacts. An empty selection cannot count as typed performance evidence.

### Edge cases

- Integer operations wrap at 64 bits, including subtraction below the minimum and multiplication beyond the maximum. Repeated arguments and nested parentheses retain their meaning.
- Bad argument kinds, wrong arity, absent argument storage, incompatible ABI, exhausted fuel, exhausted call depth and a pre-existing runtime error follow the original native boundary. No second charge or second execution is allowed.
- A missing tool, unsupported requested target or failed IR compilation gives an actionable failure and leaves prior successful output intact. Compiling without the experimental option continues to work.

## Requirements

### Functional requirements

- **FR-01** Offer two explicit experimental choices for native builds alongside the unchanged default. Record the requested and effective generator, module and per-function selection with a reason. Produce inspectable output for either experimental choice.
- **FR-02** Share one typed representation and one eligibility decision. The initial subset covers synchronous top-level functions with one or more plain `Int` parameters, one return expression, and a result provably formed from those parameters, integer literals, parentheses and binary `+`, `-`, `*`. Resolve identifiers by declaration. Preserve expression grouping. No recognition by name, fixture or sample values.
- **FR-03** Exclude methods, captures, defaults, overload ambiguity, calls, comparisons, branches, loops, division, remainder, reference operations, lifetime-qualified parameters and any construct without a proof. Keep supported but ineligible code on the ordinary native generator. Invalid code still produces the existing diagnostic.
- **FR-04** Keep exported names, signatures, source locations, native error behavior, argument validation order, budgets, callback cleanup, contracts and lifetime rules unchanged. Use scalar integer operations only for validated integer values. Handle every other value exactly as the reference compiler does. Preserve all lifetime checks with contracts Off.
- **FR-05** The direct generator must produce the arithmetic body from the shared representation. Running the C output through Clang to print IR is a toolchain control only. Both typed bodies must be free of tagged arithmetic helpers. The native entry boundary remains part of measured execution.
- **FR-06** Freeze inputs, expected outputs, generator version, flags, runner and raw measurements for the unchanged compiler before changing Gravity. Retain the old executable. Rerun it alongside both new variants. Check the post-change default against the frozen reference separately.
- **FR-07** Publish all results, including regressions, unsupported cases and inconclusive differences. A faster microbenchmark alone cannot justify switching the default or claiming faster gameplay.

### Key entities

A **typed function** has a resolved identity, ordered integer parameters, typed operations and a result. A **module** combines selected functions with ordinary native code behind the existing ABI. A **measurement** binds a build and input digest to a checked workload, target, toolchain, execution order, raw samples and outcome.

## Success Criteria

### Measurable outcomes

1. All three builds agree on at least 10,000 deterministic input tuples across multiple functions, extrema, negative results and overflow. Compare against an independent wrapping integer calculation. All boundary and mixed-module cases agree with the reference, including failures.
2. The selected functions match across both typed builds. Inspect generated artifacts and confirm the measured game calls the selected function. Renaming a function leaves eligibility unchanged. An entirely ineligible control module remains functional.
3. For each build measure a varying-input arithmetic workload and the same scheduled gameplay system at 120 and 512 entities. Exercise component reads, writes and frame retirement. Validate every update, including warm-up. Record zero live region bytes and roots after teardown. Identify these as CPU world updates without rendering.
4. Use at least 12 paired process blocks per workload, balancing all six three-way orders. For the world run at least 120 warm-up and 1,000 measured updates per process. Report median and p95 time, absolute and percentage differences, paired 95% confidence intervals across blocks, build time and code size. Compare both typed builds with the reference and directly with each other. Treat intervals spanning zero as inconclusive. Record machine and power settings, matched optimization, link boundaries and any deviations. Keep input generation and correctness checks outside timed regions.
5. The existing VM, normal C export and native installation tests remain valid. A contributor can reproduce the comparison from documented commands and determine whether any measured benefit survives the full native boundary.

## Assumptions

The initial experimental target is the available Windows x86-64 host with the project's Clang. Other platforms retain the current path. The experiment leaves Studio packaging, WebAssembly, cross-compilation, general-purpose LLVM support, VM lowering, JIT, ARC and changes to language syntax out of scope. An inconclusive or negative result is a useful outcome. Wider adoption requires a separate decision.

## AdaEngine Design

### Existing contract and ownership

[AdaScriptCompilerCore](../../Sources/AdaScriptCompilerCore/AdaScriptNativeSourceBuilder.swift) prepares native sources. Its [annotation pass](../../Sources/AdaScriptCompilerCore/AdaScriptTypeAnnotationLowerer.swift) removes the return arrow before Gravity parses the function. Parameter annotations remain available. Derive the result from the resolved expression. An authored return arrow alone provides no proof.

[Gravity](../../Sources/gravity-lang/src/compiler/gravity_aot.c) owns the typed representation, code generation and existing native entry checks. The C11 and LLVM bodies use equivalent scalar signatures and optimization boundaries. Both preserve wrapping semantics without signed overflow assumptions. The ordinary C boundary and runtime continue to own dynamic values, ECS access and memory. Preserve ABI 4 and contract version 1 under [ADR 0045](../../Documentation/ArchitectureDecisions/0045-adascript-lifetime-contracts.md). [Native build tooling](../../Sources/gravity-lang/tools/aot_build.py) owns selection, compilation and reporting. No dependency on an LLVM library in the engine or game.

### Evidence and alternatives

The [toolchain check](toolchain-check.md) establishes that the local compiler can consume textual LLVM IR. Existing generated code already benefits from Clang optimization. Comparing typed C11 with typed LLVM isolates the generator choice. Comparing each with today's output captures the practical cost of specialization, including the entry boundary. A wholesale rewrite would change several variables at once.

Use a separate benchmark under `Benchmarks/AdaScriptTypedIR/`. The [existing lifetime workload](../../Benchmarks/AdaScriptLifetime/gameplay.ada) has no eligible arithmetic function in its frame loop. Keep it unchanged as a control. The new workload calls the same typed rule in all builds with data that varies per actor and update. Retain the runner, input hashes, baseline and final comparison with this work item.

### User documentation

Update [Native AdaScript](../../Sources/AdaScripting/AdaScripting.docc/Guides/NativeAOT.md) for gameplay authors and compiler contributors. Link it from [AdaScripting Topics](../../Sources/AdaScripting/AdaScripting.docc/AdaScripting.md). Include prerequisites, the three build choices, the runnable damage example, inspection of eligibility, target limits, failure behavior and measured tradeoffs. Build and execute the example, verify the DocC link, run `python scripts/check-docc-guides.py` and the applicable Studio offline documentation check. This experiment introduces no Studio UI.
