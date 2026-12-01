# Swift protocols implemented in AdaScript

Status — Approved for implementation.

Approval — The user explicitly approved this design on 2026-12-01.

## Goal and scope

Let a compiled Swift plugin expose its own protocol and let an AdaScript class
implement that contract with `@implements`. Swift callers receive a typed adapter
and use the existing protocol API. The engine's first integration specializes
`Math.Noise` for `Vector2` and passes a script-backed implementation through the
existing `FractalNoise` initializer.

This proposal covers synchronous methods with bridgeable arguments and results.
It leaves Swift superclass inheritance, arbitrary generic protocol requirements,
UI Scene action binding, and terrain integration for separate changes.

## Plugin registration and script declarations

The compiled plugin owns the Swift protocol and registers its descriptor on the
app before scripts using that descriptor are installed. The descriptor identifies
the contract by a stable, namespaced ID and defines its method signatures,
invocation isolation, adapter factory, and failure policy. Two plugins claiming
the same contract ID produce a diagnostic.

For supported declarations, an attached Swift macro generates a descriptor and a
concrete Swift conformer at build time. An explicit descriptor and adapter also
support existing protocols such as `Noise`, whose associated type must be fixed
at the bridge. The Swift examples below illustrate proposed SDK APIs.

```swift
@MainActor
@AdaScriptInterface(id: "arcade.score-rule")
public protocol ScoreRule {
    func points(combo: Int) throws -> Int
}

public struct ArcadePlugin: Plugin {
    public init() {}

    @MainActor
    public func setup(in app: borrowing AppWorlds) {
        app.adaScriptInterfaces.register(ScoreRuleAdaScript.descriptor)
    }
}
```

```ada
@implements("arcade.score-rule", id: "arcade.combo-score")
class ComboScore {
    func points(combo: Int) -> Int {
        return combo * 100;
    }
}
```

The first ID identifies the protocol and the second identifies the script
implementation. Multiple classes can implement the same contract with distinct
IDs. The compiler checks required methods and their script signatures using the
plugin's exported schema. Missing methods, mismatched signatures, unknown
protocol IDs, and duplicate implementation IDs have source-located diagnostics.
The runtime checks that the installed plugin and bound implementation match the
validated contract before constructing the adapter.

```swift
let rule: any ScoreRule = try scripts.makeInterface(
    ScoreRuleAdaScript.descriptor,
    implementation: "arcade.combo-score"
)
let points = try rule.points(combo: 3) // 300
```

For a Swift `throws` requirement, the adapter surfaces a script invocation or
result-conversion failure as a Swift error. A nonthrowing requirement declares
its failure behavior at registration.

## Noise2D and FractalNoise

[Noise.swift](../../Sources/Math/Noise.swift) defines `Noise: Sendable` with an
associated type `Point` and the synchronous requirement
`sample(at: Point, frequency: Double) -> Double`. Register `math.noise-2d` in the
scripting integration layer, with `Point = Vector2`, using a descriptor whose
factory returns `ScriptNoise2D`. The adapter conforms to the real `Noise`
protocol. `Math` continues to own the native noise implementations and
`FractalNoise`. The [existing noise design](extensible-noise-generators.md)
provides the broader context for those APIs.

```ada
@implements("math.noise-2d", id: "game.ramp-noise")
class RampNoise {
    func sample(point: Vector2, frequency: Float) -> Float {
        return point.x * frequency;
    }
}
```

```swift
let source: ScriptNoise2D = try scripts.makeInterface(
    Noise2DAdaScript.descriptor,
    implementation: "game.ramp-noise"
)
let noise = FractalNoise(source: source, octaves: 3, frequency: 0.1)
let height = noise.sample(at: Vector2(10, 4)) // Approximately 12 / 7
```

The bridge maps the Swift `Double` frequency and result to the corresponding
AdaScript `Float` values. `FractalNoise` supplies the frequency for each octave,
and the script applies it to the coordinates. The adapter returns the script's
scalar result. Native Swift callers continue to use the same `FractalNoise` API.

### Nonthrowing sample failures

If invoking the script or decoding its result fails, the adapter returns
`Double.nan` and retains the original diagnostic for the caller. The diagnostic
includes the implementation ID and method and preserves the script location
and underlying error when available. Keep the first failure for the bound
instance so repeated sampling preserves the cause and avoids duplicate reports.
Copies of the adapter share the diagnostic for that instance.

`FractalNoise` already stops at the first non-finite result from its source and
propagates that result. The enclosing sampling operation checks `isFinite` and
uses the recorded diagnostic to report a script failure. A non-finite result
can also come from invalid numeric input, so it remains possible to report a
numeric failure without fabricating a script diagnostic. Registration and
binding failures surface before sampling through the registration or throwing
creation API.

## Runtime and tooling boundaries

- Share the exported contract schema between Studio, the compiler, the
  interpreter, and native AOT. The plugin's schema must be available before
  script validation. A host or export target needs the compiled plugin that
  supplies its adapter. Report a missing plugin or incompatible schema when
  validating that target.
- Keep adapter handles scoped to their script runtime, instance, and module
  generation. A handle from a retired module fails with a diagnostic. The
  bridge converts supported values at the call boundary and controls script
  instance lifetime.
- Preserve the protocol's invocation isolation. `Noise` is synchronous and
  `Sendable`, so its adapter must synchronize access to the script instance
  and diagnostics without a hop to `MainActor`. The scoring example uses a
  main-actor contract. Measure bridge cost on repeated `FractalNoise` sampling
  before using it in a terrain generation loop.

## Acceptance and documentation

- Register and invoke `ScoreRule` from a fixture Swift plugin in a separate
  module to prove registration works for plugin-authored protocols. Check the
  result `300` and propagation of a script invocation error to the throwing
  Swift method.
- Use a script implementation as the actual generic source of `FractalNoise`.
  Verify the sample value and per-octave frequency forwarding. Inject a failure
  during one of the octaves and verify propagation of `NaN`, preservation of the
  original diagnostic, and that later octaves are skipped. Cover invalid numeric
  input separately.
- Exercise missing plugins, duplicate IDs, signature mismatches, and retired
  handles. Validate the successful and failing examples through the interpreter
  and supported AOT path with the plugin compiled into the host. Exercise safe
  concurrent sampling for `Noise2D`.
- Add `Sources/AdaScripting/AdaScripting.docc/AdaScriptSwiftProtocols.md` for
  Swift plugin authors and AdaScript users. Link it from the Topics list in
  `Sources/AdaScripting/AdaScripting.docc/AdaScripting.md`. Build and run the
  published registration and sampling examples through the supported runtime
  paths, and build DocC to check the article and navigation before review.
