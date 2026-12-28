# Bug assessment — repeated AdaScript query lookups

- **Slug**: adascript-query-slots
- **Created**: 2026-12-27
- **Source**: user request and local Release measurements
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Report

Keep systems in AdaScript and update 10,000 entities within 5 ms. Rerun the same measurements after the fix.

## Symptom

ADR-0002 requires lowering component and field access to numeric slots with no component-name or field-name lookup in the row hot path. The current interpreter and native bridge still resolve strings on each iteration. Even a small two-coordinate update misses the frame budget. The user's 5 ms target is the test goal on the reference host, not a new portable timing guarantee.

## Reproduction

1. Build the Release engine with bundled Gravity on an M3 Pro. Register two components with two Float fields each. Populate two matching archetypes, an inactive row and an unmatched row.
2. Run an ordinary annotated system with one query, adding both velocity fields to their respective position fields in a for loop. Use the same source through AdaScriptPlugin and AdaScriptNativePlugin without native overrides. Validate all positions and velocities.
3. The measured 10,000-row scheduler update on e6e005d38 took 100.24 ms in the VM and 29.61 ms in AOT. The typed cursor took 1.75 ms. The two paths still enter Swift per property, with 10 gets and 2 sets per row in generated C. The scripting and ECS source trees are identical at 351e1f61e. Repeat on this worktree before and after the change.

## Suspected code paths

- Sources/gravity-lang/src/compiler/gravity_codegen.c and gravity_aot.c lower for-loops to generic iteration and property dispatch.
- Sources/AdaScripting/AnnotatedGravityQueryView.swift and AdaScriptNativeHost.swift resolve alias and field names repeatedly.
- Sources/AdaECS/Query/DynamicQuery.swift owns safe chunk access, filtering, write tracking and cursor lifetime.

## Root cause and remediation

High confidence from the previous isolated stack profiles. The VM bridge functions appeared in 684 of 735 script-call samples. The native get, set and next callbacks appeared in 2,296 of 2,353 corresponding samples.

Lower statically resolvable sequences of scalar field operations over a bound query to a guarded, bounded slot program in the compiler. Bind the program to the existing query permissions and reflected fields in the current world. Execute it in the existing traversal, preserving row and statement order. Preserve the ordinary iterator as the complete fallback when binding or eligibility is uncertain. Both backends must execute the user's compiled script, without generated Swift systems, changes to public syntax, weakened budgets or a new native module ABI. Use the pinned compiler because the VM and the native exporter both own the loop lowering. Changing scheduling, compiler flags, or hand-authoring a Swift replacement would not fix the missing slot lowering.

## Verification and risks

- Exercise compiler selection, ordinary iteration, multiple field names and operations, writes depending on earlier writes, aliases, inactive rows, unmatched archetypes, change ticks and invalid values, plus restricted execution and fuel limits.
- Do not replay a partially executed update. Preserve dynamic behavior for unsupported types, optional data, opaque calls, nested loops and escaped handles. Keep pointer lifetimes within the query and retain access checks.
- Recheck the original 10,000-entity Release workload including correctness guards, p50 and p95. Compare 100, 1,000 and 100,000 rows as controls and check both libraries and engine integration. Author the performance caveats in the existing scripting guide.
