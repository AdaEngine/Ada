# Native AdaScript (experimental)

Compile supported AdaScript into native code with Gravity, then install metadata
and callbacks through `AdaScriptNativePlugin`. Gravity owns C11 generation, the
C ABI and native memory. AdaEngine owns world capabilities and the ECS adapters.
Native execution does not use Gravity bytecode or fall back to the VM.

## Development dependency

The pinned Gravity revision includes `GravityAOT` for ordinary engine and Editor
builds. To develop the compiler or run export tests against a local checkout:

```sh
export ADAENGINE_GRAVITY_PACKAGE_PATH=/path/to/gravity-lang
```

The Editor package explicitly depends on `GravityAOT` and `CGravity`. A packaged
Editor also needs access to the engine checkout, Python, make, Clang and Swift.

## Compare integer code generators on Windows

If your gameplay rule spends time on integer arithmetic, you can measure the cost
of the native call and the expression separately from the rest of the game.
This experiment requires Windows x86-64, a recent build of the Gravity CLI from
this checkout, Python 3, Clang targeting MSVC and `llvm-ar`. The measured setup
uses Clang 21.1.6. Studio and ordinary exports keep using the C11 generator.

An eligible rule can look like this.

```ada
func damage(attack: Int, armor: Int) -> Int {
    return attack - armor;
}
```

Pass `20` and `7` to the exported function and expect `13`. Reversing the
advantage with `3` and `5` returns `-2`. The native source builder prepares
the module before Gravity reads it. For this isolated example save the
following prepared input as `damage.gravity`.

```text
func damage(attack: Int, armor: Int) { return attack - armor; }
```

Run these PowerShell commands from the engine root with `gravity.exe` on PATH.
Keep the three outputs in separate folders.

```powershell
$tool = "Sources/gravity-lang/tools/aot_build.py"
$gravity = (Get-Command gravity.exe).Source
python $tool damage.gravity --gravity $gravity --module damage --output ordinary/damage.c
python $tool damage.gravity --gravity $gravity --module damage --backend typed-c --output typed/damage.a
python $tool damage.gravity --gravity $gravity --module damage --backend typed-llvm --output llvm/damage.a
Get-Content llvm/damage.selection.json
```

Link the archive into the native host and call `damage_get_module()` using
`damage.h`. The ordinary export is standalone C. In each experimental folder
the C module still checks arguments, fuel, depth and errors. Its archive also
contains the scalar body when a function qualifies. Link the entire archive
so that the scalar symbol resolves.

Check `requested`, `effective` and each function's `selected` and `reason` in
the report. Look for an integer subtraction in `damage.scalar.c` or
`sub i64` in `damage.scalar.ll`. Both use the same expression and preserve
64-bit wrapping. An empty selection reports `generic`. The experimental
choices require a native archive. A rejected target or failed compilation
reports an error before publishing the new archive.

## Compile movement and hit decisions with LLVM

The optional LLVM backend can also compile a sequence of local calculations.
Here the movement rule converts a signed tick count to the same precision as
the speed. The hit rule returns a Boolean to its caller.

```ada
func advance(position: Float, speed: Float, ticks: Int) -> Float {
    var distance = speed * ticks;
    var next: Float = position + distance;
    return next;
}

func canHit(ready: Bool, attack: Int, armor: Int) -> Bool {
    var damage = attack - armor;
    var enough = damage > 0;
    return ready && enough;
}
```

With a starting position of `10.0` and speed `1.5`, four ticks produce `16.0`.
Negative two ticks produce `7.0`. A ready attacker with attack 20 can hit
armor 7. A disabled attacker or an exact tie returns false.

For the isolated CLI example, save both functions in `movement.gravity` with
the two return arrows and their result types removed. This is the same
preparation AdaEngine performs for the return annotations in this example.
Keep the parameter and local annotations. Use the same tool paths as above.

```powershell
python $tool movement.gravity --gravity $gravity --module movement --backend typed-llvm --output llvm/movement.a
python $tool movement.gravity --gravity $gravity --module movement --backend typed-c --output typed/movement.a
python $tool movement.gravity --gravity $gravity --module movement --output ordinary/movement.c
Get-Content llvm/movement.selection.json
Get-Content llvm/movement.scalar.ll
```

In the report, `params` lists the input kinds and `result` is inferred from
the expression. Each entry in `ops` gives the operation, type and operands.
A `bind` records a local value. Look for `sitofp`, `fmul` and `fadd` for movement
and a signed comparison for the hit decision. The two backends share these
type decisions and preserve the original native entry checks.

- Use plain `Int`, `Float` and `Bool` parameters on synchronous top-level
  functions. Declare one initialized local per statement. A new assignment
  can reuse that local if it keeps the same type.
- Numeric expressions support unary signs, addition, subtraction,
  multiplication and comparisons. Integer operations wrap at 64 bits.
  Mixed arithmetic and comparisons convert the integer operand to a
  double-precision `Float`. A native caller must still pass an actual
  `Float` to a `Float` parameter, even for a whole number such as `10.0`.
- Booleans support negation, equality, inequality, `&&` and `||`. The two
  operands of a supported binary expression are evaluated in source order.
- A method, dynamic call, division, reference, lifetime qualifier or
  change of local type keeps the entire function on the ordinary path when
  ordinary AOT supports it. The report explains each exclusion. Keep using
  the VM and lifetime contracts as before, including checks with contracts Off.

If the build reports an invalid scalar selection, rebuild the Gravity CLI
from the same checkout as the builder. The integer-only CLI omits type
information even for functions it leaves on the ordinary path.

On the Windows test machine the scalar LLVM build took about 46% less time
for 100,000 calls to `advance` than the integer-only LLVM build. In world
updates, the paired median improvement at 120 actors was about 3 microseconds.
At 512 actors the improvement did not repeat. Typed C11 and LLVM had similar
timings. Measure your own game before choosing a backend.

The integer experiment in `specs/098-adascript-typed-ir` found matching
machine code in both typed builds and no repeatable speedup for a scheduled
game update. See `Benchmarks/AdaScriptTypedIR` for the scalar workload and
`specs/100-adascript-llvm-types` for its measured coverage and timings.

## Run branches and loops in typed code

Use a typed helper when the same calculation runs for every actor. This
example gives the actor one extra unit on the first tick.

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

Starting at 10 gives 10, 12 and 14 for zero, one and three ticks. With
three ticks, allow at least two levels of call depth and eight units of
execution budget. Entry costs one, four loop tests cost four and three
helper entries cost three. A budget of seven fails at the final test.
Inlining preserves these charges and the depth limit.

For an integer range, the host must also provide an allocator on the
native context. Both backends allocate the same range as ordinary AOT.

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

`sumUntil(3, -2, -1)` adds 3, 2 and 1, skips zero and stops at −1. It
returns 6 and spends six units including entry. Each attempt to advance
costs one. A `break` skips the final test. With equal bounds, `...` visits
the endpoint once and `..<` visits nothing. Both forms can count down.
A missing allocator or an exhausted arena can fail even on an empty range.

Use `if`, `else if`, optional `else`, nested `while`, direct integer ranges,
`break`, `continue` and early returns. All paths to a read must initialize
the local with the same type. Every reachable exit must return the same
scalar kind. Use positional arguments of the exact parameter kinds for
direct calls within the module. A helper may follow the caller. Methods,
recursion, unproved callees and iteration over collections or ECS rows
stay on ordinary AOT. Move the numeric part of a system to a top-level
function to make it eligible.

### Inspect a helper call

Save the three functions as `ticks.gravity`, removing the return annotations
for the standalone CLI as in the movement example. Use a separate output
directory for each build.

```powershell
python $tool ticks.gravity --gravity $gravity --module ticks --backend typed-llvm --inline off --output off/ticks.a
python $tool ticks.gravity --gravity $gravity --module ticks --backend typed-llvm --inline auto --output auto/ticks.a
python $tool ticks.gravity --gravity $gravity --module ticks --backend typed-c --inline auto --output typed/ticks.a
Get-Content auto/ticks.selection.json
llvm-objdump -dr off/ticks.a
llvm-objdump -dr auto/ticks.a
```

In `functions`, find `advanceTicks`. Follow its `calls` entry for `stepValue`
to the target index, source line and decision. The default `auto` policy
allows a leaf with no loop and at most 32 operation records, including
arguments and returns. Its record count times the number of selected call
sites must be at most 128. Larger helpers stay callable through a direct
typed call. `off` retains the typed calls. Every helper keeps its checked
export.

The selection report records the compiler's decision. The generated
`.scalar.ll` still shows the call before optimization. In the disassembly,
look inside the caller's scalar symbol for a call or relocation to the
helper's scalar symbol. It disappears with automatic inlining in this
example. Calls to runtime budget and depth checks remain.

In the Windows control flow trial, automatic LLVM inlining cut the
100,000-call batch time by another 7% after typed loops and direct calls
were enabled. The full reduction from the previous LLVM build was about
77%. For scheduled updates with 120 and 512 actors, both median intervals
included zero. The test excluded rendering. See
`specs/101-adascript-llvm-flow/comparison.md` for the four builds and limits.

## Automatic Editor export

For an AdaScript project, choose **Build → Export AdaScript to macOS…** or
**Build → Export AdaScript to Web…**. Documents are saved before exporting.

The exporter loads project and locked library sources, performs type checking,
prepares native host conveniences and calls Gravity's `tools/aot_build.py`.
Modules containing `static` declarations select the full AdaScript VM before
compilation, because Gravity AOT does not yet implement static class state.
These exports package the same source module and interpreter used by the editor;
their `ada-native-export.json` marker records `runtime: interpreted`. Modules on
the native path record `runtime: aot` and resolve imports before C generation.
The native path creates the archive and C accessor target. Both paths create a
game executable package, resource bundle and detached scene payloads. The native path checks the generated module's
metadata, component/resource bindings and startup-system configuration before building the player. macOS
exports include an `.app`; Web exports invoke the existing `export-web` plugin
for the engine/game WASM, JavaScript loader and resource manifests.

Outputs go to `Exports/macOS` or `Exports/Web`. Compilation and packaging happen
in an unpublished directory. Failed exports preserve previous output. An
existing directory is replaced only if it has the native-export marker. The
archive and generated SwiftPM package remain available alongside the player.
Generated packages use public GitHub dependencies by default. For an installed
SDK or compiler checkout, set `ADAENGINE_PACKAGE_PATH` and
`ADAENGINE_GRAVITY_PACKAGE_PATH` explicitly when rebuilding.
The `.a` in the package is a host-platform archive; Web builds compile its C
source for the WASI target rather than linking the host archive.

Web uses Swift 6.3.2 and `swift-6.3.2-RELEASE_wasm` by default. The generated package pins JavaScriptKit 0.59.0 for the browser runtime. Override with
`ADA_WEB_SWIFT_EXECUTABLE` and `ADA_WEB_SWIFT_SDK`. Exporting does not publish a
website, sign an app, create an XCFramework or deploy to an iOS device.

## Runtime capabilities

The VM and native compiler share the mandatory `@borrow`, `@noescape`,
`@frame` and `@scene` checks in <doc:AdaScriptLifetimeContracts>. A call to an
immediate callback can use a directly resolved function or an inline literal.
Native code keeps the call's captured locals on the active call stack.
Rebuild exported modules with ABI 4 and lifetime contract version 1. A header,
runtime or metadata mismatch requires a compatible rebuild.

- `@component` and `@replicated_component` structs register world-local native
  schemas. Queries reuse the existing dynamic cursor and resolve with/without
  filters; component writes update normal ECS change ticks.
- `@resource` declarations use `AdaScriptNativeResources`. `autoInsert: true`
  supplies missing defaults. Registered Swift resources use reflected access;
  `@resource(Input)` supplies the existing input-action snapshot.
- `@system` installs native callbacks in the declared scheduler. Before/after
  dependencies and an explicit startup system are validated. Structural commands
  declare deferred world access; source-defined resources use one conservative
  write-access carrier.
- `context.world` supports spawn, insert, remove, despawn, changeScene and
  reloadScene. Structural mutations use `Commands`, and scene-spawned entities
  are tracked by `SceneNavigator` for replacement/reload.
- Native component constructors use registered engine constructor descriptors.
  Editor preparation resolves named arguments and defaults to those descriptors.
- `Assets.load`, typed loads/preloads and saves use AdaAssets handles and its
  scoped cache. Web player assets preload asynchronously during plugin setup;
  callbacks can then resolve cached references synchronously. Uncached Web loads
  and Web filesystem saves report errors. `Assets.loadAsync` and typed async loads
  run through the same cache without blocking callbacks. Native async saves use
  AdaAssets on supported filesystems and report a detached failure result on Web.
- Typed commands and replicated schemas register in the existing multiplayer
  registry. Native systems send through its outgoing queue, bind received
  commands, and dispatch RPC handlers with the authenticated source. Editor
  preparation retains declarations while adapting RPC parameter metadata.
  Networking requires source schema metadata through the plugin's `sources`
  initializer argument and `MultiplayerPlugin` installed first.
- `async`/`await` execute compiled coroutines. `Tasks.start`, `Tasks.promise`,
  `Tasks.nextFrame`, `Time.sleep` (game time) and `Time.sleepRealTime` work in
  native systems and scriptable objects. Locals, expression temporaries and loop
  cursors survive suspension. Each owner resumes inside its declared scheduler
  or lifecycle access. Removing an owner, replacing a scene or stopping the plugin
  cancels pending tasks and operations; task count, resume count and execution fuel
  are bounded.
- `@scriptable` supplies native ready/update/fixedUpdate/event/destroy callbacks,
  required components, exported state and the existing Codable registry envelope.

Exported scenes preserve hierarchy and prefabs, persist camera settings while rebuilding transient camera render components, and resolve tile map handles after asynchronous asset preloading. Transform position/scale animations are serialized
as versioned `KeyframeClip` JSON, including interpolation curves and once/loop/
ping-pong modes, and restored as `KeyframeAnimator` components. Nested prefabs
preserve their clips.

The exported player installs the project's input actions, feature plugins,
physics configuration and scene entry. macOS multiplayer uses LocalTCPTransport;
Web accepts the existing browser-lobby session and CloudWebSocketTransport, or
runs solo with InMemoryTransport when no lobby session is supplied.

Host capabilities expire after the synchronous callback. World/resource/input
handles and component drafts cannot be used after suspension. A receiver can
read freshly rebound declared resources; aliases to earlier callback capabilities
fail with a stale-handle error. Explicit `@nonsendable` values are rejected at
suspension, including values nested in objects/lists. Timer/asset operation results
are detached and may survive suspension. The Gravity
facade serializes native storage and host callbacks with a per-module lock and
keeps code owners alive for all metadata reads. Its default allocation limit is
64 MiB. Detached Swift operation handles are traced from live native owners and
task frames so per-frame timers remain bounded; C arena garbage collection and
native hot reload are not implemented.

## Limits and validation

This remains an experimental compiler subset. Unsupported Gravity constructs,
AdaScript views/tools remain unavailable and fail explicitly.
No unsupported construct silently switches to interpreted execution.

`Movement.ada` validates native ECS/lifecycle integration.
`Lifetime.ada` exercises the same typed helpers, fixed-step counters, scene
slots and attachment retirement on the VM and in generated native code.
`HostAdapters.ada` goes through the native source preparation step and validates
world commands, Input, constructor capabilities and multiplayer round trips.
`Async.ada` validates coroutine state, native promises, clocks, cancellation,
borrowed capability expiry and scriptable lifecycle. Gravity executes the same
async C host proof under sanitizers and in freestanding WASM with no VM imports.

```sh
swift test --filter AdaScriptNative
```

Editor export tests run a real multi-source AOT compiler, link and execute its
archive from a C host, detach scene payloads, parse the generated player and
check that failure preserves the old export. Separate app/browser validation is
needed for rendering and deployment evidence. Browser AudioPlugin uses a
miniaudio mixer with its device disabled and sends copied Float32 PCM to Web Audio.
The export bundles `engine-audio.js` for every product. Output waits for a trusted
pointer/key gesture to resume AudioContext; mixing does not advance while output
is suspended. WAV data and playback copies use independent owned decoders.
Cloud relay Host/Peer acceptance remains separate validation work.
