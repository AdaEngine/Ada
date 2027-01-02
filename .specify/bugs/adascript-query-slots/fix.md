# Bug fix — resolve AdaScript query fields once per loop

- **Slug**: adascript-query-slots
- **Fixed**: 2026-12-28
- **Assessment**: ./assessment.md
- **Status**: applied

## Summary

The compiler lowers a bounded set of scalar stores to the query slots specified by ADR-0002.
The host binds these slots for the current world and executes the stores on the ordinary
dynamic cursor. System logic, access annotations and the scheduler entry point stay in AdaScript.

## Changes

| Area | Change | Invariant |
|---|---|---|
| `src/compiler/gravity_query.{c,h}`, `gravity_codegen.c`, `gravity_aot.c` | Share the resolved-AST matcher between both backends | Match the actual query, loop variable and local views. Decline the entire body on any unsupported expression. |
| Gravity IR, optimizer, opcode table, dispatch and disassembler | Use the previously reserved third opcode slot and isolate the descriptor from mutable literals | The normal iterator remains in the bytecode. Rebuild new bytecode with a matching VM. |
| `gravity_aot_objects.h`, `AdaScriptNativeHost.swift` | Use an optional host call through the existing ABI 3 layout | Charge one tick per attempted next, stop on an invalid store, never replay a partial traversal. |
| `GravityQueryProgram.swift`, `GravityVirtualMachine.swift`, `AnnotatedGravityQueryView.swift` | Check receiver and method identity before skipping iteration. Pass tokens and row IDs through the original method descriptors for ordinary loops. | Respect overrides, nested cursors, lease expiry and GC roots. |
| `AnnotatedGravityScriptPlugin.swift`, `AdaScriptQuerySlots.swift` | Bind exact slots and permissions on first use and cache only metadata on the prepared query | No per-row string lookup for supported stores. No cross-world reuse. Keep community and test instrumentation. |
| `RuntimeComponent.swift`, `QueryFieldProgram.swift`, `DynamicQuery.swift` | Check runtime value tags before writing. Run stores in source order using the existing filters, pointer accessors, ticks and journal. | No row pointers escape. Validate dense row identity before omitting the location lookup after storage changes. |
| Scripting performance guide, Studio offline catalog and Gravity provenance | Document eligibility, compatibility and the opt-in performance test | The same instructions ship in the existing user guide. |

## Tests and verification

- `QueryCompilerTests` checks accepting, declining and absent hosts, bounded programs and mutable literal isolation.
- `QueryFieldProgramTests` checks fuel, change tracking, storage order, overflow and mixed payloads.
- `AdaScriptQuerySlotTests` covers the real VM, reload, aliases, traversal, restricted execution, member collisions and iterator overrides.
- `NativeQuerySlotTests` uses the generated `AdaScriptAOTFixture/QuerySlots.ada` export, checks fallback and execution limits, and includes the opt-in 10,000-row probe. The manifest excludes the source fixture from C compilation.
- The Release budget test failed against the original scheduler in both modes, then passed with bound slots. The platform smoke regenerated the C fixture, exercised VM dispatch and serialization, and verified the host operation on macOS and wasm32. The C harnesses passed AddressSanitizer.

## Deviations from assessment

Profiling the ordinary iterator also exposed repeated boxing of scalar tokens and row IDs. The fix
therefore includes a guarded Swift binding for those three registered descriptors and a direct
first traversal with independent storage for nested ones. The ordinary loop body stays in the VM.
The mixed-payload test required distinguishing indexed runtime layouts from opaque custom accessors.
A comparison before two scalar stores initially triggered per-row name resolution again. A single
numeric guard now shares the same bound operands, with the original Float comparison rules for
each backend. The test corpus includes both sides of the comparison and an ordinary `if/else`
control. False rows still advance the iterator without calling a setter.
Changes to the vendored IR and runtime tables implement the shared lowering. Touched files also
received the mechanical whitespace and SwiftLint corrections required by the contribution checks.
The Swift compiler requires the AdaUtils import for the SparseSet subscript. Explicit types
on the entity location and chunk column lookups make that dependency visible to SourceKit.
Declaration analysis also found an unused internal class-list helper in the Swift binding.
It was removed, and the synchronized weak registry is now accessed through its own shared
instance so that the type and its callers are explicit.

SwiftPM builds all test targets before applying a name filter. The opt-in Release probe exposed
a Swift 6.3.2 isolation error in the original `Tests/AdaUITests/GlassMetalRenderingTests.swift`.
Compiling that single unchanged source with the Release arguments reproduced the error. Passing
the command buffer as a local main-actor helper parameter kept submission and the continuation
together. Running the test also exposed nine rejected copies from an RGBA image to its BGRA
snapshot despite passing pixel assertions. Explicitly matching the source format removed those
validation failures. The test still commits the same command, waits for its timing callback and
compares the pixels. These test-only changes were local to the benchmark setup on the original
revision. The bridge patch leaves the newer cross-platform GPU fixture on main unchanged.

## Follow-up

Measure each game's actual scripts. Loops with arbitrary method calls, mixed values or complex
expressions still perform their usual script operations per row.
