# Implementation plan for AdaScript conditional compilation

- **Item** 095-adascript-conditional-compilation
- **Working branch** `codex/playground-adaai-reliability`, preserving pre-existing work
- **Date** 2026-12-31
- **Input** [Approved specification](spec.md) at revision `0a10339a`

## Summary

Select active source before any semantic consumers. Deliver one set of version facts and Boolean rules for build conditions, runtime predicates and attributes. Carry site-specific errors and warnings from analysis to editor and CLI. Exercise the generated and packaged game, including interpreted source payloads.

## Technical context

Swift 6.2 language mode, SwiftPM, Foundation, Swift Testing and the repository's existing VM and AOT bindings. Use the pinned toolchain for each host. No new dependencies. Project flags are optional in the existing build configuration and named targets. Leave installed library files immutable. Use a fast path for unchanged source, bounded parsing for untrusted text and immutable runtime values without per-frame version parsing.

See [research](research.md), [values and invariants](data-model.md), [grammar](contracts/conditions.md) and [validation scenarios](quickstart.md).

## Constitution check

The approval record names the reviewed revision. Scope each exact file with the Ada runner before modification and keep an original snapshot for overlapping user edits. Scope extensions must use the same approved language contract. No new Studio visual surfaces, vendored code or changes to validation rules. After research the compiler and editor package boundaries, test-first workflow and published guide requirements remain applicable.

## Project structure

- Compiler. Under `Sources/AdaScriptCompilerCore/`, introduce `AdaScriptConditions.swift`, `AdaScriptConditionalCompilation.swift`, `AdaScriptAvailability.swift` and helpers. Integrate with `AdaScriptModuleGraph.swift`, `AdaScriptNativeSourceBuilder.swift`, `AdaScriptSyntaxParser.swift`, `AdaScriptAnnotationCatalog.swift`, `AdaScriptAnalyzer.swift`, `AdaScriptReferenceIndex.swift`, `AdaWebPlayerProject.swift` and `AdaWebPlayerBundle.swift`. The selection output is the input to contract checks, schema extraction and backend choice.
- Runtime. Under `Sources/AdaScripting/`, integrate `GravityScriptModule.swift`, `AnnotatedGravityScriptPlugin.swift`, native host and plugin entry points, `AdaScriptToolRuntime.swift`, `AdaScriptCommandRuntime.swift`, `AdaScriptGeneratorRunner.swift` and test loading. Preserve original untrusted input checks. Share release identity with staged SDKs and keep engine metadata independent of Studio.
- Distribution. Update `Plugins/AdaScriptBuildPlugin/AdaScriptBuildPlugin.swift` and `Plugins/AdaScriptGeneratorTool/AdaScriptGeneratorTool.swift` for target inputs. Ensure explicit configuration propagates before validation and no disabled arms ship. A build tool without an effective destination must diagnose a missing required input.
- Studio. Under `Editor/Sources/AdaEditor/`, use `ProjectSystem.swift` and the existing target projection. Pass effective context through `Tooling/EditorAdaScriptProjectBuilder.swift`, `Tooling/EditorScriptableObjectCatalog.swift`, `Tooling/EditorCLI.swift`, `Tooling/EditorAdaScriptNativeExporter.swift`, `Tooling/EditorAppleBuild.swift`, Windows, Mirror and Community packaging. Keep tool discovery, validation and activation consistent. Use `Editor/Sources/GravityLanguageCore/GravityWorkspace.swift` for authoring diagnostics. Extend the runner scope with the exact consuming files as needed.
- Documentation. Add `Documentation/ArchitectureDecisions/0043-adascript-conditional-compilation.md` and its index. Publish `Sources/AdaScripting/AdaScripting.docc/AdaScriptConditionalCompilation.md`, with links in `AdaScripting.md`, `AdaScriptLanguage.md`, `AdaScriptAnnotations.md` and `AdaScriptLibraries.md`. Update `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioTools.md` and `StudioBuildExport.md` through the existing Studio guide. Refresh the generated offline catalog.

## AdaEngine validation

Start with `Tests/AdaScriptCompilerCoreTests/AdaScriptConditionTests.swift`. Use `swift test --filter AdaScriptConditionTests` through the Ada TDD runner, isolating the same compiler sources and tests in a scratch Swift package for rapid cycles when needed. Require a real disabled import or native selection failure before code. Repeat for version guards and annotations in `Tests/AdaScriptCompilerCoreTests/AdaScriptAvailabilityTests.swift`. Extend `Tests/AdaScriptingTests/AdaScriptConditionRuntimeTests.swift` and `Editor/Tests/AdaEditorTests/EditorAdaScriptConditionTests.swift` for execution, staged artifacts, tool roles and CLI. Record each Red, Green and Refactor result and run owning and downstream suites. Keep path lists in the runner's task scope.

Check SwiftLint, compiler analysis, tests and sensitive inputs with the contribution profile. Run staged exports and inspect marker absence on Windows, macOS, Apple devices, Android and Web where available. Exercise the browser over HTTP and compare independent runtime identities. Build the DocC catalogs, run the examples, check navigation and both guide validation commands in the quickstart. Use preflight, Review and independent Ada review followed by Done verification. Distinguish missing host checks, unrelated baseline issues and actual failures.
