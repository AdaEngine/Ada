import AdaECS

/// Scheduler metadata aggregated from registered scriptable object descriptors.
@propertyWrapper
public final class ScriptableObjectAccess: SystemParameter, @unchecked Sendable {
    public var wrappedValue: ScriptableObjectAccess { self }

    public var access: SystemAccessSet {
        var access = ScriptableObjectRegistry.combinedDeclaredAccess()
        access.addResourceRead(SceneNavigator.self)
        return access
    }

    public init() {}

    public init(from _: World) {}

    public func update(from _: World) {}
}
