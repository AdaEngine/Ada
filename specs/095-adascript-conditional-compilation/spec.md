# Feature Specification — AdaScript conditional compilation, availability and deprecation

- **Work item** `095-adascript-conditional-compilation` (feature)
- **Created** 2026-12-31
- **Status** Draft for human approval
- **Input** Strip inactive code from builds. Let games select a target OS at compile time and check the running OS at execution. Let libraries select compatible AdaEngine APIs, and let tools and build scripts adapt to the Studio release. Mark functions and methods with their minimum versions or a deprecation warning.

## Clarifications

### Session 2026-12-31

- A library needs a minimum Studio version to select different behavior on older and newer releases. The check is more specific than detecting an editor session.
- The requested syntax is `if #available(AdaEngine, 2.1, *)`. Use a separate `AdaStudio` subject with the same comma-separated syntax. The numbers below are examples.
- Studio availability applies only to tools and Studio system or build scripts, including their helpers. Gameplay skips that branch, even when Studio launches or builds it.
- The author also requested declaration attributes. `@available` specifies the minimum version for a method or function. `@deprecated` marks an older API and guides callers toward its replacement.

## User Scenarios & Testing

### User Story 1 - Ship a clean Release (P1)

A developer keeps a diagnostic routine next to the game logic. Debug can call the routine. Release contains neither the routine nor its private strings.

```ada
#if DEBUG
func traceSpawn() {
    print("spawn-debug-only");
}
#endif

func spawnLabel() {
    #if DEBUG
    traceSpawn();
    #endif
    #if os(macOS)
    return "Mac";
    #elseif os(iOS)
    return "iPhone or iPad";
    #else
    return "Other";
    #endif
}
```

**Independent test.** Build twice from the same directory and inspect the resulting game and its source payloads.

1. **Given** a Debug game, **when** it calls `spawnLabel()`, **then** it prints the marker once.
2. **Given** a Release game, **when** it runs, **then** there is no print, and inspection finds neither marker nor debug declaration even in embedded scripts.
3. **Given** a Mac building for iOS, **when** the build selects the label, **then** it selects the iOS branch. A missing import confined to the Mac branch cannot fail this build.

### User Story 2 - Share code across engine and Studio releases (P1)

A game library chooses an adapter before its imports are checked. When both paths compile, an ordinary condition can change behavior at runtime.

```ada
#if available(AdaEngine, 2.1, *)
func adapter() { return "new"; }
#else
func adapter() { return "legacy"; }
#endif

func behavior() {
    if #available(AdaEngine, 2.1, *) { return "new engine"; }
    return "legacy";
}
```

A Studio tool checks the editor release before calling a changed tool API. Its own package version and declared tool API level are independent of this check. This helper makes the choice visible without requiring a future API.

```ada
func toolPath() {
    if #available(AdaStudio, 2.1, *) { return "new Studio"; }
    return "legacy";
}
```

**Independent test.** Exercise the same helper in a Studio tool, a Studio-hosted build script and a game. Import the same locked game library while varying the two versions independently. Replace the new adapter's body with a call available only in the newer SDK.

1. **Given** engine 2.0 and Studio 2.1, **when** a tool runs, **then** it takes the new Studio path and the engine check fails. Gameplay uses the legacy adapter and skips the Studio branch.
2. **Given** engine 2.1 and Studio 2.0, **when** the tool runs, **then** it uses the older Studio path. Gameplay uses the new engine adapter. Neither build changes the library or lock.
3. **Given** a tool that calls a changed editor method, **when** it checks Studio availability on the older host, **then** it never calls the new method. If the import or declaration itself cannot compile there, `#if available(AdaStudio, 2.1, *)` excludes it before validation.
4. **Given** Studio 2.1 launches Play or exports a game, **when** game code tests Studio availability, **then** the result is false in both cases. The same condition in Studio's own build script uses 2.1.

### User Story 3 - Choose behavior on the device (P1)

A game with a deployment minimum below iOS 27 can still use a newer behavior on a compatible device.

```ada
func inputMode() {
    if #os(macOS) { return "desktop"; }
    if (#os(iOS) && #available(iOS, 27, *)) {
        return "new touch";
    }
    return "standard";
}
```

**Independent test.** Use the same iOS game on either side of the threshold. Compare the macOS and Android results.

1. **Given** an iOS build supporting earlier devices, **when** the OS changes from 26.9 to 27.0, **then** the result changes from `standard` to `new touch` without rebuilding.
2. **Given** a different OS, **when** the function runs, **then** it returns `desktop` on macOS and `standard` on Android.

### User Story 4 - Give callers version and migration guidance (P1)

An author marks a new tool method with its minimum Studio version. The old method stays callable while users migrate.

```ada
class InspectorAdapter {
    @available(AdaStudio, 2.1, *)
    func inspectSelection() { return "new"; }

    @deprecated(message: "Use inspectSelection on Studio 2.1 or later.", renamed: "inspectSelection")
    func inspect() { return "legacy"; }
}

func inspectWith(adapter: InspectorAdapter) {
    if #available(AdaStudio, 2.1, *) {
        return adapter.inspectSelection();
    }
    return adapter.inspect();
}
```

**Independent test.** Call the methods from a tool with and without the guard, then move the same requirements to free functions imported from another file. Exercise a dynamic call on an older host.

1. **Given** Studio 2.0, **when** a caller uses the new method without a sufficient guard, **then** compilation names the method, its required version and a suitable guard at the use site. A check for AdaEngine 2.1 or Studio 2.0 is insufficient.
2. **Given** the example above, **when** Studio 2.0 runs the tool, **then** the legacy method returns `legacy`. Studio 2.1 returns `new`. Analysis reports a non-blocking warning at the old call with the migration message and suggested replacement.
3. **Given** a dynamic receiver whose method cannot be resolved during analysis, **when** code invokes an unavailable method, **then** the host reports an availability error before the method body can change any state.

### Edge Cases

- A directive inside a quoted string, line comment or nested block comment is text. Preserve existing hash syntax such as compiler fixtures and shebangs.
- Empty branches, indented directives, nested inactive groups, missing terminators, repeated `#else`, malformed versions, CRLF and non-ASCII text before an error must preserve source identity.
- A change of target, defines or SDK with identical sources can change imports, registered types and the selected runtime. A failed reload keeps the last working generation.

## Requirements

### Functional Requirements

- **FR-001.** Support line-based `#if`, zero or more `#elseif`, optional final `#else` and `#endif` in each file. A directive starts at the first non-whitespace character on its line. Allow trailing line comments and nesting around imports, annotations, declarations, members and statements. Select only the first matching branch of an active group. A group without a match or fallback contributes nothing.
- **FR-002.** Conditions support case-sensitive flags, `os(name)`, `available(subject, version, *)`, parentheses and, in descending precedence, `!`, `&&`, `||`. Exactly one of `DEBUG` and `RELEASE` is set by the game configuration. Honor the effective build invocation, then active project target, then that operation's existing default. Explicit Release always clears `DEBUG`, including builds produced by a Debug Studio.
- **FR-003.** Allow custom Boolean flags such as `DEMO` in `build.adaScriptDefines` in `.ada/project.json` and the corresponding named target. For example, `"adaScriptDefines": ["DEMO"]` enables `#if DEMO`. An absent list is empty. A flag is an ASCII identifier starting with a letter or underscore, followed by letters, digits or underscores. Duplicates have no effect. Reject invalid names and overrides of `DEBUG`, `RELEASE`, `os` and `available`. An unset flag evaluates to false. An installed library sees the consuming game's flags.
- **FR-004.** `#if os(macOS)` uses the destination. Runtime `if #os(macOS)` uses the executing environment. Recognize `macOS`, `iOS` (including iPadOS), `tvOS`, `watchOS`, `visionOS`, `Windows`, `Linux`, `Android` and `Web` for their respective platforms. Simulators identify as the simulated OS. Browser/WASI execution identifies as Web without guessing the underlying desktop OS. Recognition adds no new deployment support.
- **FR-005.** Version predicates accept one subject, a numeric minimum and a required final `*`. Accept one to three nonnegative decimal integer components. Compare numerically from major through patch, padding missing parts with zero. Equality passes. Reject malformed or overflowing components. `2.10` exceeds `2.9`, and `2.1` equals `2.1.0`.
- **FR-006.** For `AdaEngine` and `AdaStudio`, always check the named product independently on any OS. The star cannot make an older or absent product pass. For `AdaEngine`, compare the selected SDK at compile time and the loaded engine at runtime. For `AdaStudio`, use the Studio release only in the tool and service contexts below. Missing or unverifiable versions yield false. Warn when the host cannot determine an expected compile-time version. Gameplay has no Studio version by design and needs no warning.
- **FR-007.** For Apple OS subjects, `#if available(iOS, 27, *)` compares the matching target's declared minimum deployment version. `if #available(iOS, 27, *)` compares the actual running version. An unknown matching version yields false. As in [Swift's OS availability rule](https://github.com/swiftlang/swift-book/blob/main/TSPL.docc/LanguageGuide/ControlFlow.md#checking-api-availability), the star admits other operating systems. Pair the check with `os(iOS)` or `#os(iOS)` for iOS-only behavior. Diagnose unsupported version subjects.
- **FR-008.** Runtime `#os` and `#available` produce Boolean values. Accept a single predicate immediately after `if` or `else if` and ordinary parenthesized Boolean combinations. Both branches compile according to the existing type and contract modes. Evaluating predicates requires no filesystem, network, process access or new script permissions. Names such as `available` in authored code retain their meaning. Version comparison uses facts fixed for the running module, with no per-frame metadata parsing.
- **FR-009.** Apply selection before imports, declarations, annotations, schemas, strict checks, contracts, test discovery, lint of executable code and choice of native or interpreted execution. An inactive body may refer to APIs or imports absent on the target. It must have balanced strings, comments and directives. Bound nesting and condition complexity with source-located errors instead of a crash. Validate directive syntax even in inactive groups. Give errors at the original file, line and UTF-16 column for unknown OS names, malformed conditions or unmatched directives. Never activate a partial result.
- **FR-010.** Use the same selection for project files, unsaved edits, installed libraries, Studio analysis and Play, tests, reload, CLI, generated Swift packages and exports. Exclude inactive text, literals and registrations from game payloads, generated source maps, bytecode, native output and copies of scripts staged as resources. Preserve original sources, pins and unrelated assets. Inactive `static` declarations cannot force interpreted execution. Preserve existing project membership, import safety, validation and sandbox rules.
- **FR-011.** Re-evaluate when configuration, flags, destination, deployment floor or product versions change. Never reuse a previous target's compiled output for a different selection. Validate the whole candidate before reload, require a rebuild for incompatible generated layouts, and preserve the previous working game or export after an error.
- **FR-012.** The host explicitly identifies a Studio tool, system script or build script. Its imported helpers inherit that context. Both `#if available(AdaStudio, 2.1, *)` and `if #available(AdaStudio, 2.1, *)` check the release of that host. In a gameplay compilation the directive selects the fallback and strips the Studio branch. In gameplay execution the runtime predicate returns false and the normal `else` can run. This includes game tests, in-editor Play, detached Play, Mirror, Community and standalone games. Compiling a game in Studio never turns its sources into build scripts.
- **FR-013.** Accept `@available(subject, version, *)` on AdaScript free functions and instance or static methods. The subject, version comparison and wildcard follow the corresponding predicate. Requirements for different subjects on a declaration all apply. Diagnose duplicate subjects, invalid arguments and unsupported targets at the attribute. An attribute describes a callable and does not by itself strip its body.
- **FR-014.** In dynamic and strict modes, check each statically resolved use against its declaration, including imports, aliases and typed methods. Accept a sufficient build guarantee, an enclosing callable's equal or stronger requirement, or a matching guard that must hold on the path to the use. Cover the true arm, conjunctions and negative checks that return early. A weaker version, unrelated subject or alternative branch that bypasses the check supplies no guarantee. Suggest the needed condition on failure. A stored callable, dynamic receiver or host callback cannot bypass the minimum. Refuse an unavailable invocation before its body runs.
- **FR-015.** Accept `@deprecated` on the same declarations, optionally with nonempty string arguments `message:` and/or `renamed:`. It can coexist with `@available`. Reject repeated attributes, duplicate labels, unknown arguments and invalid targets. Emit one non-blocking warning per resolved active use, including the location, original name and any supplied migration guidance. Keep the old implementation callable. The suggested name is informational. Never rewrite a call or infer a match from spelling alone.
- **FR-016.** Surface availability errors and deprecation warnings through Studio diagnostics and command-line validation/build output with matching locations and severity. A deprecation alone leaves validation, Play and export successful. Avoid duplicate warnings from separate compiler phases, inactive code, the declaration itself, unrelated same-named methods and comments. An unavailable use reports the blocking error first.

### Key Entities

- **Build context.** The script's role, effective configuration, custom defines, target OS and deployment floor, selected AdaEngine SDK version and optional Studio tool host version for one compilation.
- **Runtime context.** The executing OS, OS version, loaded engine version and optional Studio tool host version. A script can query these facts but cannot set them.
- **Callable requirements.** Minimum versions and optional deprecation guidance attached to a specific declaration, retained across imports and member lookup.
- **Selected source.** Active portions of one original file, with its path and diagnostic positions retained. A consumer must never select a previously discarded branch again.

## Success Criteria

### Measurable Outcomes

- **SC-001.** Build Debug → Release → Debug without a clean. The debug marker appears in each Debug run and has zero occurrences in every unpacked Release script payload or executable. Repeat with a custom flag toggled independently and a locked library containing a debug-only declaration.
- **SC-002.** Build one fixture for macOS, iOS and Web from a different host where supported. Verify exactly one platform branch per target and identical results in validation, Play for that target, generated bindings and export. Exercise all recognized OS identities in controlled tests and distinguish device results from simulated inputs.
- **SC-003.** For engine and Studio separately, verify below, equal, above, missing and multi-digit minor versions. Verify a real tool action and a Studio-hosted generator. Verify the Studio check stays false in Play and in a standalone game built by the same Studio, including Debug. Swap the older and newer product without editing the library. Verify a new-only import never resolves on the older target. Run the ordinary predicates through both the interpreter and native code.
- **SC-004.** A minimum iOS 18 build takes the earlier compile-time path even on iOS 27. The same game's runtime condition changes exactly at 27. Verify the wildcard with and without the OS guard on another platform.
- **SC-005.** Malformed or excessively nested groups, misspelled platforms, missing stars, bad versions and active source errors report the original locations, including in libraries. Test CRLF, Unicode, quoted directives, comments and nested false branches. A failed reload keeps working behavior. Existing projects without directives retain their behavior. A disabled `static` member cannot change the chosen execution backend.
- **SC-006.** A library author can use the published examples to choose a compatible adapter, verify its fallback and inspect a Release export for the missing marker.
- **SC-007.** With the same portable source transfer, an Android receiver and an iOS receiver each select their own code. A public transfer carries no debug-only marker. Invalid flag names or attempts to redefine `DEBUG` fail at the project setting. Check that the selected code cannot regain restricted host access.
- **SC-008.** In both typing modes, verify free functions, imported aliases, instance and static methods. Accept an equal or stronger guard, a matching caller requirement and an already sufficient target. Reject an unguarded call on an older target, a weak guard, an unrelated product and an unsafe disjunction. An unavailable indirect call leaves a side-effect counter at zero.
- **SC-009.** Compare diagnostics for bare and detailed `@deprecated` in Studio and the CLI. One resolved use produces one warning at its exact location and still executes. Confirm zero warnings for an inactive use or unrelated symbol with the same spelling. Invalid or misplaced attributes fail at their source locations.

## Assumptions

- The language covers conditional inclusion and version checks. General macro expansion, text substitution, dependency resolution, automatic inference of API release dates, deprecation of types or stored properties and new settings screens are outside scope. Custom flags use existing project files and host build inputs. Only AdaScript execution is in scope. This adds no new build hook system or prompt language.
- OS identity covers all listed platforms. Versioned OS checks initially cover the Apple OS names above. Unsupported version subjects are errors, so `Android` cannot be confused with a particular Android API level.
- A library using this syntax requires a compiler that recognizes it. Supporting a Studio release predating the syntax requires a compatible library revision or a compiler backport. The existing lock and restore contract stays intact.

## AdaEngine Design

### Ownership and compatibility

[AdaScript modules](../../Documentation/ArchitectureDecisions/0001-ada-script-annotation-modules.md), [transactional reload](../../Documentation/ArchitectureDecisions/0007-ada-script-runtime-and-hot-reload.md), [runtime configuration](../../Documentation/ArchitectureDecisions/0009-adascript-runtime-configuration.md) and [test isolation](../../Documentation/ArchitectureDecisions/0024-ada-script-testing.md) remain in force. Record the shared language contract in a new architecture decision upon approval.

`AdaScriptCompilerCore` owns the language rules and source locations. `AdaScripting` owns runtime facts and equivalent behavior in the VM and native player. Studio supplies the effective project, target, tool and SDK information to validation, source selection, tests and packaging. Route all existing consumers through the same language contract. Keep editor dependencies out of the compiler. Existing runtime restrictions apply even if a version check succeeds.

The [SwiftPM generator](../../Plugins/AdaScriptGeneratorTool/AdaScriptGeneratorTool.swift) embeds source and creates native types. [Studio export](../../Editor/Sources/AdaEditor/Tooling/EditorAdaScriptNativeExporter.swift) can select an interpreter before compilation and preserve generated source. Filtering only at runtime would leak debug code and let inactive declarations affect the build. A generator running on the build machine must use the game's actual target and configuration. If required destination facts are unavailable, report the missing input before publishing a target-specific build.

For portable source transfers such as Mirror and Community, discard configuration-inactive code before distribution. Public releases always exclude Debug. Where a destination is unknown, retain only unresolved target-dependent choices until the receiving player selects its own branch before analysis and execution. Never use an iPad placeholder as proof of the receiving OS. Authored projects and multi-target source archives remain distinct from final single-target game builds.

### Product versions

[Engine.engineVersion](../../Sources/AdaPlatform/AdaEngine.swift) currently defaults to a mutable `0.1.0`, and the [staged SDK manifest](../../Editor/scripts/stage-build-sdk.py) does not identify an engine release. Use one immutable engine release value shared by the SDK and its runtime. Keep unversioned development builds conservative. Do not infer this value from scene metadata, project minimums, the Studio version or the latest Git tag. A selected external SDK supplies its own version. A version match never grants access to a missing host service.

Use the [Studio release metadata](../../Editor/Sources/AdaEditor/Tooling/EditorCLIResources.swift) including normalized tags such as `editor-v1.2.0-20261204`. Local and CI labels without a release number supply no known version.

### Studio tools and service scripts

[Studio tools](../../Documentation/ArchitectureDecisions/0023-studio-tools-ui-panels.md) are separate modules. Use the same host context for package validation, tool discovery, schema and permission checks, activation, actions and reload. Re-evaluate the installed source on a Studio update. The release predicate never replaces `@tool(api: ...)`, package requirements, user grants or sandbox limits. For a tool, the compilation target is its host platform, even if the current game targets another OS.

Include Studio project [commands](../010-adascript-cli-commands/spec.md), Studio-run [asset generators](../../Documentation/ArchitectureDecisions/0026-scripted-asset-generation-and-autonomous-studio.md) and AdaScript system or build jobs explicitly invoked by Studio. A game `@system` remains gameplay. A function named `build`, a folder name or the editor executable alone cannot enable Studio availability. Game builds carry no Studio version for this predicate. Use directives to remove Studio-only imports or symbols from shared source.

### Callable contracts

The [annotation catalog](../../Sources/AdaScriptCompilerCore/AdaScriptAnnotationCatalog.swift) and [resolved references](../../Sources/AdaScriptCompilerCore/AdaScriptReferenceIndex.swift) already distinguish declarations and use sites. Keep these rules shared across Studio, build tools and runtime validation. Raw name matching would confuse unrelated methods and aliases. Use the same version semantics for compile-time facts and runtime checks. Only the conditional directives promise removal of source. A minimum version protects use of the declaration while deprecation advises a migration.

### User documentation

Publish `Sources/AdaScripting/AdaScripting.docc/AdaScriptConditionalCompilation.md` for game, tool and library authors. Link it under Essentials in `Sources/AdaScripting/AdaScripting.docc/AdaScripting.md` and from `AdaScriptLanguage.md`, `AdaScriptAnnotations.md` and `AdaScriptLibraries.md` in the same catalog. Explain configuration and custom flags, target selection, the wildcard, product version sources, fallback behavior, older compilers, runtime cost and the limits of stripping. Document both attributes in `AdaScriptAnnotations.md` with a guarded method, an invalid call and a verified migration warning. Update `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioBuildExport.md` for effective targets and exported scripts. Add the tool example to `StudioTools.md` in that Studio guide directory and verify both entries through the Studio guide navigation.

Run the article's sample game, tool and library at the documented boundaries, inspect the Release payload, build the affected DocC catalogs, regenerate the Studio offline guide, run `python Editor/scripts/update-offline-documentation.py --check` and `python scripts/check-docc-guides.py`, and verify navigation.
