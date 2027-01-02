# AdaScript scalar types for the LLVM backend

| Review item | Value |
| --- | --- |
| Work item | `100-adascript-llvm-types`, improvement to [098](../098-adascript-typed-ir/spec.md) |
| Requested direction | Develop LLVM as a native backend while retaining C11 |
| Revision | 2027-01-01, proposed for review |

A gameplay author should be able to name intermediate results, compute motion in floating point and return a decision from native code. The same script must keep working in the ordinary C11 export. The first milestone extends the compiler's internal type system without changing the language or requiring new annotations.

## User Scenarios & Testing

### 1. Compute movement with local values (P1)

```adascript
func advance(position: Float, speed: Float, ticks: Int) -> Float {
    var distance = speed * ticks;
    var next: Float = position + distance;
    return next;
}
```

With `(10.0, 1.5, 4)` the result is `Float(16.0)`. With `(10.0, 1.5, -2)` it is `Float(7.0)`. The ordinary build and both typed builds agree. The LLVM output contains a signed integer to floating conversion, multiplication and addition. Renaming a local or leaving out its redundant annotation preserves eligibility.

### 2. Return a decision (P1)

```adascript
func canHit(ready: Bool, attack: Int, armor: Int) -> Bool {
    var damage = attack - armor;
    var enough = damage > 0;
    return ready && enough;
}
```

The result is true for `(true, 20, 7)`, false for `(false, 20, 7)` and false for `(true, 7, 7)`. The caller sees the existing Boolean value kind. A separate function that returns `attack - armor` still returns an integer.

### 3. Understand native coverage (P2)

A compiler contributor builds one module containing both examples, an integer rule from 098, and a loop. The selection report explains which functions use typed code and why the loop stays on the ordinary path. An invalid source preserves the ordinary diagnostic and the last successful archive. A warning can coexist with a successful build.

### Edge cases

- Integer overflow wraps even inside a later floating expression. Compare signed integers before any unrelated floating conversion. Exercise both operand orders and the precision boundary at 2⁵³.
- Distinguish signed zero, finite extremes, subnormal inputs, overflow to infinity and NaNs supplied by a native caller. Preserve the existing rejection of non-finite source literals.
- An accepted noncanonical Boolean payload or a region with a scalar type name cannot be read as an unchecked scalar. A missing argument, type mismatch, budget failure or earlier error retains the original result and context.
- Uninitialized locals, incompatible annotations, and inferred type changes cannot justify a partial specialization. Existing compiler errors stay errors.

## Requirements

### Functional requirements

**FR-01. Backend choice.** Continue direct LLVM generation through `--backend typed-llvm`. Keep ordinary C11 as default and `--backend typed-c` as a separate comparison backend. Both typed modes consume the same verified representation. A selected body is emitted directly from it. C11 continues to provide the module boundary and all ordinary bodies. No source changes, additional runtime library or Studio setting are required.

**FR-02. Type evidence.** For synchronous top-level functions with one or more plain canonical scalar parameters, track the type of each parameter, literal, local definition, operand, conversion, intermediate result and return. Resolve reads by declaration and latest preceding assignment. Infer the actual result from the resolved operations. The analyzer's return arrow is erased before Gravity and cannot prove a native return kind. Preserve existing source diagnostics, aliases and type-checking modes.

**FR-03. Scalar semantics.** Support parentheses, scalar literals and references with these operations.

| Inputs | Operators | Result and rule |
| --- | --- | --- |
| `Int` | unary `+`, `-`, binary `+`, `-`, `*` | Signed 64-bit result with wrapping arithmetic |
| `Float` | same | Binary64 result at each operation, preserving grouping and signed zero |
| Mixed `Int` and `Float` | binary `+`, `-`, `*` | Convert the signed integer operand to binary64 at that operation |
| Numeric pair | `<`, `<=`, `>`, `>=`, `==`, `!=` | `Bool`, signed for two integers, binary64 otherwise. With NaN only inequality is true |
| `Bool` | `!`, `==`, `!=`, `&&`, `||` | `Bool`, preserving native operand order and evaluation |

Keep promotion inside expressions distinct from argument checking. A native parameter declared `Float` retains its existing exact kind check. No implicit narrowing or arithmetic on Boolean values enters the typed subset.

**FR-04. Local flow.** Allow a straight-line sequence of initialized single-name local declarations and standalone simple assignments to those locals, followed by one return. Infer an unannotated local from its initializer. Each explicit annotation and later assignment must agree exactly with the inferred kind. Reuse an earlier computed value without reevaluating its expression. An assignment reads the previous value before replacing it. Preserve all 098 qualifying functions.

**FR-05. Whole-function fallback.** If the proof fails, leave the entire function on the existing native path. This includes dynamic values, noncanonical type names, parameters with lifetime qualifiers, references, vectors, component access, calls, branches, loops, division, remainder, captures, async and methods. Preserve rejection of constructs unsupported by ordinary AOT. Neither a supported neighbor nor an unsupported function changes another function's eligibility.

**FR-06. Checked execution.** Keep ABI 4, contracts 1, argument checks, copy semantics, exact value tags, fuel, depth, source locations, callback restoration, error order and lifetime enforcement including Off. Only lower exact scalar tags and canonical Boolean payloads after the normal checks. Other accepted values follow the ordinary body exactly once with the same budget. No duplicated validation, allocation or callback effects.

**FR-07. Inspectability.** Retain per-function selection status and reason, source identity, requested and effective backend. Expose parameter types, local definitions, typed operations, explicit conversions and inferred return kind for selected functions. Verify that every value is defined before use and every operand, conversion and result has a valid type. A malformed typed record is a build error before output publication. Empty selection is reported as generic. Preserve the existing separation of compiler diagnostics from generated data.

**FR-08. Measurement.** Freeze and run the previous implementation before modifying compiler sources. Compare the same checked workloads after the change. Report coverage, regressions, uncertainty and build cost even when gameplay time is unchanged.

### Key entities

A **scalar value** carries one known kind. A **local definition** associates a resolved variable at a program point with a scalar value. A **typed function** has an ordered signature, verified value definitions and one result. A **selection report** records that decision for each function in a module.

## Success Criteria

### Measurable outcomes

1. Build both examples through the actual native source preparation and invoke their exported entries. Both typed generators select the same functions, including a local reassignment, a mixed expression in each order and a function whose two floating parameters are multiplied without any decimal literal. Check actual native execution and the absence of tagged arithmetic calls inside selected bodies.
2. Compare ordinary C11, typed C11 and direct LLVM against independent expected results over at least 10,000 deterministic inputs covering all supported operations and result kinds. Include signed extrema, crossings of 2⁵³, both zero signs, subnormals, infinities, NaN, both Boolean states and a multiply-add where fusion changes the result. Compare tags and payloads bitwise except that NaNs compare by classification. Verify wrapping before promotion and signed comparisons after wrapping.
3. Exercise an unsupported-only module, a mixed module, mismatched local kinds, wrong argument tags, noncanonical Boolean arguments, bad ABI, sticky errors, callback restoration, depth and fuel exhaustion. Require matching diagnostics, values, context and publication behavior. Test invalid operand types and unresolved value uses in the typed representation. Keep the 098 parity tests, ordinary fixtures, VM checks and 097 lifetime checks green where previously passing.
4. Before backend changes, freeze the new workload and run the current 098 ordinary and LLVM builds, recording actual selection. Preserve the prior executable and inputs. Replay that LLVM executable alongside the new LLVM and typed C11 builds, with a separate post-change ordinary control. Use a changing-input call test and scheduled world updates at 120 and 512 entities with per-entity calls to newly eligible functions. Keep the same work, flags, host and link boundaries. Verify results, component changes and region teardown outside timing. Repeat the original 098 integer workload as a regression control.
5. For each main workload use at least 12 paired process blocks balanced over the six orders, 100 timed call batches of 100,000 calls after warm-up, and 120 warm-up plus 1,000 measured world updates per process as applicable. Report raw samples, medians, p95, absolute and percentage changes, paired 95% intervals, code size and build time. Report intervals crossing zero as inconclusive. CPU updates exclude rendering. Correct typing and coverage are required regardless of timing.

## Assumptions

The first target is the current Windows x86-64 MSVC archive workflow. Existing platform exports, Studio packaging and VM execution stay available as before. This milestone leaves function inlining, cross-function inference, general control flow, vector layouts, direct ECS storage access, new language types, ARC and a change of default backend for separate decisions.

## AdaEngine Design

### Type ownership and compatibility

[AdaScriptCompilerCore](../../Sources/AdaScriptCompilerCore/AdaScriptNativeSourceBuilder.swift) retains responsibility for language diagnostics and native preparation. The [analyzer](../../Sources/AdaScriptCompilerCore/AdaScriptAnalyzer.swift) can estimate multiplication from decimal tokens, and [source preparation](../../Sources/AdaScriptCompilerCore/AdaScriptTypeAnnotationLowerer.swift) removes result annotations. Neither is sufficient evidence for machine-level types. The [native entry](../../Sources/gravity-lang/src/shared/gravity_aot_objects.h) checks canonical argument tags even where the [analysis model](../../Sources/AdaScriptCompilerCore/AdaScriptAnalysisModels.swift) accepts a wider assignment. Changing that mismatch would change existing behavior and is outside this backend improvement.

[Gravity](../../Sources/gravity-lang/src/compiler/gravity_aot_typed.h) owns one typed representation derived from resolved declarations. The [native builder](../../Sources/gravity-lang/tools/aot_build.py) consumes the same verified operations in both generators. LLVM uses `i64`, `double` and internal `i1`. A canonical 0 or 1 in a 64-bit integer slot crosses the private Boolean call boundary to keep C and LLVM signatures consistent. Float constants preserve the parsed binary64 value. Exclude fast math, reassociation, fused contraction and integer overflow assumptions that would change [ordinary results](../../Sources/gravity-lang/src/shared/gravity_aot_runtime.h).

[098 found equivalent generated machine code](../098-adascript-typed-ir/comparison.md) for a one-expression integer rule. Extending type coverage tests a more useful workload. Sharing one set of type decisions keeps the C11 control meaningful. Replacing the complete runtime or relaxing native validation would obscure that comparison.

### Documentation

Expand [Native AdaScript](../../Sources/AdaScripting/AdaScripting.docc/Guides/NativeAOT.md) for gameplay authors and compiler contributors. Keep it linked from [AdaScripting Topics](../../Sources/AdaScripting/AdaScripting.docc/AdaScripting.md). Include both examples, the argument versus expression distinction, supported operations, source preparation, selection inspection, fallback and benchmark limits. Execute the examples, verify the DocC links, run `python scripts/check-docc-guides.py`, refresh affected Studio offline entries and check them with `python Editor/scripts/update-offline-documentation.py --check`. Document the replay commands with the benchmark.
