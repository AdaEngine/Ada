# Implementation plan — AdaScript lifetime contracts

**Item** `097-adascript-lifetime-contracts` · **Working branch** `codex/playground-adaai-reliability` · **Date** 2026-12-31 · [Approved specification](spec.md)

## Summary

Measure current behavior first. Add one mandatory AdaScript lifetime analysis for both execution modes. Lower proven synchronous operations to Gravity and generated native C. Bind checked region storage to outer world frames and actual scene installations. Rerun the frozen old binary alongside the unchanged and opted-in inputs on the new binary. Report each case even if it slows down.

## Technical context

SwiftPM and Swift 6.2 language mode, pinned host compiler from `Tools/ada-toolchain.json`, CGravity and its Swift bindings, standalone AOT C and Swift Testing. Python 3.11+ drives the benchmark and retained evidence. No external runtime dependency or new project switch. Use the root package, the Editor package for tooling consumers and a separate Windows benchmark host. Check the existing Gravity dependency override. Never mix headers, objects or runtime selections from different builds.

Each world and active module receives bounded frame and scene storage on demand. AOT retains its 64 MiB default total limit. Ordinary scripts keep their allocator and collector. Measure the 100,000-iteration controls, 120 actors, multi-chunk reads, 10,000 frames and 100 replacements under [SC-001–007](spec.md#measurable-outcomes). No promised improvement threshold.

## Constitution check

| Gate | Before research | After design |
| --- | --- | --- |
| Approved scope | Human accepted revision `345103de`, recorded locally | Same file hash. Keep ARC and general closures out of scope. |
| Ownership | Inspect package, compiler entry points, ABI, scheduler and navigation | Use their owning targets. Keep ECS independent of scripting and keep standalone AOT independent of the VM. |
| Evidence | Require behavioral Red before each production slice | Freeze A0 first. Proceed to matched Green, Refactor, suites, product checks and independent review. |
| Author experience | Require user article and discoverable examples | Include guide, linked topics, actual example runs, export and offline checks. No editor UI changes. |

The plan satisfies the project rules. Execution and platform evidence remain separate gates. Never include concurrent unrelated changes in the registered task scope.

## Project structure

[Research](research.md) records the source and measurement decisions. [Data model](data-model.md) defines ownership transitions. [Interface contract](contracts/lifetime.md) binds the analysis to the backends. [Quickstart](quickstart.md) defines the acceptance run. [Tasks](tasks.md) orders changes and tests.

The following paths are relative to the named directories. Register exact paths with the runner before editing. Add further paths there if a call site requires a change.

| Owner | Files and responsibility |
| --- | --- |
| `Benchmarks/AdaScriptLifetime` | `run.py`, `results.py`, `test_results.py`, `build.py`, `prepare.swift`, `workloads.ada`, `callbacks.ada`, `gameplay.ada`, `host.c`, `probe.h`, `ecs.swift`, `README.md`. Capture, build, verify and compare. |
| `Sources/AdaScriptCompilerCore` | `AdaScriptContracts.swift`, `AdaScriptLifetimeAnalysis.swift`, `AdaScriptLifetimeLowerer.swift`, `AdaScriptSyntaxParser.swift`, `AdaScriptAnalysisModels.swift`, `AdaScriptAnnotationCatalog.swift`, `AdaScriptAnalyzer.swift`, `AdaScriptNativeSourceBuilder.swift`, `AdaScriptTypeAnnotationLowerer.swift`. Resolve call and storage rules before erasure. |
| `Sources/gravity-lang/src` | `shared/gravity_lifetime.h`, `shared/gravity_value.h`, `shared/gravity_value.c`, `shared/gravity_macros.h`, `runtime/gravity_vm.c`, `runtime/gravity_vm.h`, `runtime/gravity_core.c`. Bounded regional values, VM dispatch and GC isolation. |
| `Sources/gravity-lang` | `src/compiler/gravity_aot.c`, `src/compiler/gravity_aot_metadata.c`, `src/shared/gravity_aot_runtime.h`, `src/shared/gravity_aot_objects.h`, `tools/aot_build.py`, `binding/GravityAOT/NativeModule.swift`, `binding/GravitySwift/GravityVirtualMachine.swift`. Native execution, version checks and host entries. |
| `Sources` | `AdaECS/Scheduler.swift`, `AdaECS/World/World.swift`, `AdaScene/SceneNavigator.swift`. Notify observers at real owner boundaries. |
| `Sources/AdaScripting` | `GravityScriptModule.swift`, `AdaScriptLifetimeHost.swift`, `AnnotatedGravityScriptPlugin.swift`, `AnnotatedGravityQueryView.swift`, `AdaScriptNativePlugin.swift`, `AdaScriptTestWorld.swift`. Bind entries to live owners, protect queries and shared slots, handle errors and teardown. |
| Consumers | `Plugins/AdaScriptGeneratorTool/AdaScriptGeneratorTool.swift` and `Editor/Sources/GravityLanguageCore/GravityWorkspace.swift`. Require shared diagnostics, source ranges and valid exports. |
| Tests | `Tests/AdaScriptCompilerCoreTests/AdaScriptLifetimeTests.swift`, `Tests/AdaScriptingTests/AdaScriptLifetimeRuntimeTests.swift`, `Tests/AdaECSTests/WorldFrameTests.swift`, `Tests/AdaSceneTests/SceneLifetimeTests.swift`, generated native fixtures under `Tests/AdaScriptAOTFixture`. |

## Stages and evidence

1. **US4, baseline.** A standalone runner preserves exact old inputs, compiler invocations, production objects, executable, dependencies, counters and raw samples. Use the [measurement protocol](spec.md#benchmark-first-then-change-gravity) and an intentionally wrong expected value as a negative control. Reject drift in the production inputs at close. Retain the A0 report in this item before changing production. No semantic edit can precede this step.
2. **US1 and US3, analysis.** Resolve parameters and full signatures, return paths, scalar derivation, typed calls, aliases and escapes. Analyze all selected files even when optional contracts are off. Share the result across compiler, editor, drafts and exports. Preserve lexical identifiers. Lower approved direct callbacks and short captures with source mapping. Reject unproven effects and unsafe suspension.
3. **US2 and US3, execution.** Add separate checked storage with lazy slots, class and list layouts, bounded growth, tracing guards, failure unwinding and ABI compatibility. Integrate world and scene transitions, attachment teardown, row boundaries, generation changes and access conflicts. Execute both guide examples, budget and stale-reference probes against real implementations. Exercise GC and same-address reuse.
4. **US4, comparison.** Check that the retained old sources and binaries are intact. Replay A, B and C in all six orders with the original harness and oracle. Report compatible cases, non-comparable controls, noise, tails, GC pauses, counts, peak and retained bytes and capacity failures. Keep platform and product evidence distinct.

## AdaEngine validation

Use `python script/check_contribution.py` with task `097-adascript-lifetime-contracts`, the existing pinned environment and unmodified profiles. Begin with `spec-kit check-plan` and `spec-kit code`, register the article and scope, and check `preflight`. For each testable slice run `tdd` in Red, Green and Refactor with identical test inputs. Start with `python -m unittest discover -s Benchmarks/AdaScriptLifetime -p test_results.py`. Use `swift test --filter AdaScriptLifetimeTests` for type and escape behavior, `swift test --filter AdaScriptLifetimeRuntimeTests` for real execution, and `swift test --filter 'WorldFrameTests|SceneLifetimeTests'` for lifecycle integration. A missing tool or build failure cannot qualify as Red. Run the broader compiler, scripting, ECS, scene and Editor suites and exercise generated C separately.

Use `python ada_tool.py` for engine builds. Validate Windows, macOS, Linux, applicable Apple mobile systems, Android and WASM on actual hosts. Run sanitizers where supported. Verify editor analysis, CLI, embedded play and exports with backend identity and expected effects. List untested platforms as blocked. Preserve the shared build and retain any isolated scratch used for a cache mismatch.

Deliver `Sources/AdaScripting/AdaScripting.docc/AdaScriptLifetimeContracts.md` in Essentials in `AdaScripting.md` with cross-links from `AdaScriptLanguage.md`, `AdaScriptAnnotations.md`, `AdaScriptECS.md`, `AdaScriptDiagnosticsAndPerformance.md` and `Guides/NativeAOT.md` in that catalog. Execute the examples and rejected escape, build DocC and check links, `python scripts/check-docc-guides.py` and `python Editor/scripts/update-offline-documentation.py --check`. Record the decision in `Documentation/ArchitectureDecisions/0045-adascript-lifetime-contracts.md` and its `README.md` index.

Converge against all acceptance scenarios, run the full Review profile and supply an independent reviewer with the approved revision, scoped diff, TDD records, benchmark evidence, article and validation report. Resolve findings, repeat affected checks and review, then verify Done. Missing required platforms remain blockers.
