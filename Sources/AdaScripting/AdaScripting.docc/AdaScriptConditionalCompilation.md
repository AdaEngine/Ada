# Conditional compilation and API versions

Keep a debugging aid in your project and leave it out of a shipped game. Choose an adapter for an installed library, or take advantage of a new feature on the device running the game.

## Choose when to make the decision

| Question | Write | When it takes effect |
| --- | --- | --- |
| Should the build include this diagnostic? | `#if DEBUG` | Before the compiler reads imports or registers types |
| Am I building for iPhone or iPad? | `#if os(iOS)` | When selecting the destination |
| Does the selected SDK supply this API? | `#if available(AdaEngine, 2.1, *)` | Before checking the module |
| Is the game running on macOS? | `if #os(macOS)` | During execution |
| Can this tool use a new Studio API? | `if #available(AdaStudio, 2.1, *)` | In the Studio process running the tool |

Only a conditional compilation group removes code from the build. Both arms of an ordinary `if` must compile. Use the build-time form around an import or a declaration that the older SDK cannot understand.

## Strip a debug helper

Add this code to a `.ada` file. Call `spawnLabel()` once from a game system or a test.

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

1. Build in Debug. Each call prints `spawn-debug-only` once and returns the destination's label.
2. Export in Release to a fresh folder. The label stays the same for the same destination. The call produces no trace.
3. Unpack the export. Search the game's executable, generated sources and script assets for both `traceSpawn` and `spawn-debug-only`. With ripgrep, run `rg -a 'traceSpawn|spawn-debug-only' path/to/unpacked-game`. Expect zero matches in this example.
4. Switch back to Debug. The trace returns without changing the source.

Studio selects the configuration from the build command first, then the active build target, then the operation's default. Exactly one of `DEBUG` and `RELEASE` is true. A Debug copy of Studio can build a Release game.

The global `print` function runs in the interpreter. If this debug helper is the only code that needs the interpreter, Studio can use native compilation again in Release. A method you name `print` does not change this choice.

### Cross-compile with SwiftPM

The AdaScript build plugin reads the game's build configuration. The Web and Android export tools supply their destination, and Xcode supplies the platform name or SDK. For a custom SwiftPM cross-build, set `ADAENGINE_ADASCRIPT_PLATFORM` to the AdaScript OS name in the build environment. For example, set it to `Web` when invoking SwiftPM with a WASI SDK on Linux. For Apple builds, also provide the deployment setting for that OS, such as `IPHONEOS_DEPLOYMENT_TARGET=18.0`.

Some SwiftPM versions describe the machine running the plugin when building for another OS. Generated code that depends on the destination checks the Swift target and stops the build on a mismatch. Correct the platform setting and rebuild. Checking only the AdaEngine version needs no OS override.

## Add a project flag

Add `adaScriptDefines` to the `build` object in `.ada/project.json`. If the project has named build targets, put the list in the chosen target's `build` object.

```json
{
  "build": {
    "system": "adascript",
    "configuration": "release",
    "adaScriptDefines": ["DEMO"]
  }
}
```

```ada
func levelLimit() {
    #if DEMO && (os(Web) || os(Android))
    return 3;
    #else
    return 20;
    #endif
}
```

A Release build with `DEMO` returns 3 on Web and Android. Remove the flag to get 20 everywhere. A missing list is empty. Duplicate flags have no effect. Use case-sensitive ASCII letters, digits and underscores. Start with a letter or underscore. The names `DEBUG`, `RELEASE`, `os` and `available` are reserved.

Place each directive on its own line. Indentation and a trailing `//` comment are allowed. The first matching arm wins. You can nest groups and use `!`, `&&` and `||` in that order of precedence. Keep strings, comments and groups balanced even in an unused arm. The compiler checks the directives there. The limits are 64 nested groups, 256 tokens per condition and 32 levels of expression nesting.

## Check the device

A game can support iOS 18 and enable a feature on iOS 27 without requiring a second build.

```ada
func inputMode() {
    if #os(macOS) { return "desktop"; }
    if (#os(iOS) && #available(iOS, 27, *)) {
        return "new touch";
    }
    return "standard";
}
```

An iPhone running 26.9 returns `standard`. At 27.0 it returns `new touch`. Android returns `standard`. The `*` admits other operating systems for an Apple version check. Pair it with `#os(iOS)` to restrict the feature to iPhone and iPad. A build-time check of `available(iOS, 27, *)` uses the declared deployment minimum, so a minimum of 18 still selects the earlier path.

Use `macOS`, `iOS`, `tvOS`, `watchOS`, `visionOS`, `Windows`, `Linux`, `Android` or `Web` with `os`. Simulators use the simulated OS. A browser reports `Web`. Only the Apple names support version checks. Recognizing a name does not add a build destination.

Use a single predicate immediately after `if` or `else if`. Enclose a combined expression in parentheses. The host captures the running platform and versions when it loads the module. Checks require no script permission or repeated version-string parsing per frame.

In a string such as `"Running on Web: \(#os(Web))"`, the expression inside `\(…)` runs when the string is built. Availability checks and deprecation warnings apply to calls there as well. Studio selects the interpreter for a module with active string interpolation because the native compiler cannot emit it. Community games still disallow interpolation.

## Maintain a library across releases

A restored library sees the consuming game's configuration and flags. The following adapter works without changing the library lock.

```ada
#if available(AdaEngine, 2.1, *)
func adapter() { return "new"; }
#else
func adapter() { return "legacy"; }
#endif
```

Select an older SDK to get `legacy`. An SDK at 2.1 or later selects `new`. For ordinary runtime branching, `if #available(AdaEngine, 2.1, *)` queries the loaded engine. Versions take one to three decimal components. Missing components are zero. Version 2.10 is newer than 2.9.

The `*` never admits an absent or older product. Unknown versions fail the check. The compiler warns if it expects a version it cannot identify. Studio checks use the editor release only in Studio tools, project commands and Studio-hosted generator scripts, including their imported helpers. Gameplay, a game `@system`, Play, tests and exported games skip Studio-only branches. A tool still needs its declared API level and permissions.

For an API you publish, put `@available(AdaStudio, 2.1, *)` on the new method and `@deprecated(renamed: "inspectSelection")` on the old one. See <doc:AdaScriptAnnotations> for a guarded call and migration warning. Compilers predating this syntax need an earlier compatible library revision or a compiler update.

## What ships

The compiler selects source before it checks imports, discovers tests, builds schemas and chooses native or interpreted execution. An inactive static member cannot change that choice. Ordinary runtime branches and the bodies of annotated functions can still ship. Treat secrets separately from source code.

A portable Mirror session or Community package may reach several platforms. The sender checks shared imports and rejects calls to Studio APIs without a suitable guard. The package keeps choices that depend on the receiver's OS and engine. Each player selects those branches and validates its complete module before starting the game. Public packages discard Debug code before transfer. A project archive intended for editing keeps the original files. When a flag changes the generated component layout, rebuild the game. A failed reload leaves the last working generation in place.

## See also

- <doc:AdaScriptLanguage>
- <doc:AdaScriptAnnotations>
- <doc:AdaScriptLibraries>
