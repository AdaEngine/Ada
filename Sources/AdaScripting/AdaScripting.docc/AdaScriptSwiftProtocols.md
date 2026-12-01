# Implement Swift protocols in AdaScript

Register a Swift protocol with the app, implement its methods in AdaScript, and pass the resulting adapter to Swift code.

## Register a plugin contract

Use the macro for synchronous throwing methods on a main-actor protocol.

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

Install the plugin before the script module. After registering the contracts in a tooling host,
call `try app.adaScriptInterfaces.writeSchema(to: projectRoot)`. Keep the resulting
`.ada/swift-protocols.json` with the project so Studio and the SwiftPM AdaScript build plugin
can validate `@implements`. The app still needs the compiled Swift plugin at runtime.
Studio Play and the generated native export player provide engine contracts such as Noise2D.
For a custom contract, link the declaring plugin into a Swift host and register it before
installing the script module. A custom native AOT host passes the original script sources to
the native plugin to validate the compiled implementations against the registered schemas.

```ada
@implements("arcade.score-rule", id: "arcade.combo-score")
class ComboScore {
    func points(combo: Int) -> Int {
        return combo * 100;
    }
}
```

```swift
let rule: any ScoreRule = try scripts.makeInterface(
    ScoreRuleAdaScript.descriptor,
    implementation: "arcade.combo-score"
)
let points = try rule.points(combo: 3) // 300
```

The first ID names the contract. The implementation ID names one script class within the
module. Method names, parameter names, and AdaScript types must match the schema.
The Swift throwing method forwards invocation and result conversion failures.

## Use AdaScript as a FractalNoise source

`math.noise-2d` is the engine contract for a `Math.Noise` source with `Point = Vector2`.

```ada
@implements("math.noise-2d", id: "game.ramp-noise")
class RampNoise {
    func sample(point: Vector2, frequency: Float) -> Float {
        return point[0] * frequency;
    }
}
```

```swift
let source = try scripts.makeInterface(
    Noise2DAdaScript.descriptor,
    implementation: "game.ramp-noise"
)
let fractal = FractalNoise(source: source, octaves: 3, frequency: 0.1)
let height = fractal.sample(at: Vector2(10, 4)) // Approximately 12 / 7
if !height.isFinite, let diagnostic = source.firstFailure {
    print(diagnostic)
}
```

A script call or result conversion failure returns `Double.nan`. `firstFailure` retains
the original error for that bound instance. Check `isFinite` even when
`firstFailure` is empty, because invalid numeric input can also produce a non-finite value.
Each interpreted adapter owns its own script instance and module globals. An error in one adapter
leaves other adapters and the gameplay VM available. Create a new adapter after replacing the
script module.

Native AOT stores bridge lists in the module's allocation arena. Sustained sampling uses that
arena's finite budget until the module is released. Measure repeated sampling with a representative
workload before using a script-backed source for bulk terrain generation.
