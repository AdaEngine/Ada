import AdaApp
import AdaScripting

@MainActor
@AdaScriptInterface(id: "fixture.score")
public protocol InterfaceFixtureScore {
    func points(combo: Int) throws -> Int
}

public struct InterfaceFixturePlugin: Plugin {
    public init() {}

    @MainActor
    public func setup(in app: borrowing AppWorlds) {
        app.adaScriptInterfaces.register(InterfaceFixtureScoreAdaScript.descriptor)
    }
}
