import AdaApp
import AdaECS
import AdaScriptCompilerCore
import AdaUtils
import Foundation
import Math
import Synchronization

public enum AdaScriptInterfaceError: LocalizedError, Equatable, Sendable {
    case unavailable(String)
    case invalidResult(String)
    case execution([String])

    public var errorDescription: String? {
        switch self {
        case let .unavailable(name): "Swift interface '\(name)' is unavailable."
        case let .invalidResult(method): "Swift interface '\(method)' returned an incompatible value."
        case let .execution(diagnostics): diagnostics.joined(separator: "\n")
        }
    }
}

/// A rooted instance of a validated AdaScript interface implementation.
public final class AdaScriptInterfaceInvocation: Sendable {
    private let definition: AdaScriptSwiftConformance
    private let invoke: @Sendable (String, [ReflectedFieldValue]) throws -> ReflectedFieldValue
    private let release: @Sendable () -> Void

    package init(
        definition: AdaScriptSwiftConformance,
        invoke: @escaping @Sendable (String, [ReflectedFieldValue]) throws -> ReflectedFieldValue,
        release: @escaping @Sendable () -> Void
    ) {
        self.definition = definition
        self.invoke = invoke
        self.release = release
    }

    deinit { release() }

    func sourceContext(for method: String) -> String {
        "\(definition.sourcePath):\(definition.range.start.line + 1): \(definition.id).\(method)"
    }

    public func call(_ method: String, arguments: [ReflectedFieldValue] = []) throws -> ReflectedFieldValue {
        try invoke(method, arguments)
    }
}

/// A plugin-owned interface schema and the factory for its concrete Swift adapter.
public struct AdaScriptInterfaceDescriptor<Adapter> {
    public let contract: AdaScriptSwiftProtocol
    let makeAdapter: @MainActor (AdaScriptInterfaceInvocation) -> Adapter

    public init(
        contract: AdaScriptSwiftProtocol,
        makeAdapter: @escaping @MainActor (AdaScriptInterfaceInvocation) -> Adapter
    ) {
        self.contract = contract
        self.makeAdapter = makeAdapter
    }
}

@MainActor
public final class AdaScriptInterfaceRegistry: Resource {
    private var registered: [String: AdaScriptSwiftProtocol] = [AdaScriptSwiftProtocol.noise2D.id: .noise2D]
    private var descriptors: [String: Any] = [AdaScriptSwiftProtocol.noise2D.id: Noise2DAdaScript.descriptor]
    private var ambiguous: Set<String> = []
    public private(set) var diagnostics: [String] = []

    public init() {}

    public func register<Adapter>(_ descriptor: AdaScriptInterfaceDescriptor<Adapter>) {
        let contract = descriptor.contract
        guard registered[contract.id] == nil else {
            if ambiguous.insert(contract.id).inserted {
                diagnostics.append("Duplicate AdaScript interface ID '\(contract.id)'")
            }
            return
        }
        registered[contract.id] = contract
        descriptors[contract.id] = descriptor
    }

    func descriptor<Adapter>(matching request: AdaScriptInterfaceDescriptor<Adapter>) -> AdaScriptInterfaceDescriptor<Adapter>? {
        let id = request.contract.id
        guard !ambiguous.contains(id), let descriptor = descriptors[id] as? AdaScriptInterfaceDescriptor<Adapter>,
            descriptor.contract == request.contract else { return nil }
        return descriptor
    }

    package var contracts: [AdaScriptSwiftProtocol] {
        registered.values.filter { !ambiguous.contains($0.id) }.sorted { $0.id < $1.id }
    }

    /// Exports registered custom contracts for Studio and the AdaScript build plugin.
    public func writeSchema(to projectRoot: URL) throws {
        guard diagnostics.isEmpty else { throw AdaScriptInterfaceError.execution(diagnostics) }
        let url = projectRoot.appendingPathComponent(AdaScriptSwiftProtocol.schemaPath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let schema = try encoder.encode(contracts.filter { $0.id != AdaScriptSwiftProtocol.noise2D.id })
        #if os(WASI)
            try schema.write(to: url)
        #else
            try schema.write(to: url, options: .atomic)
        #endif
    }
}

extension AppWorlds {
    @MainActor
    public var adaScriptInterfaces: AdaScriptInterfaceRegistry {
        if let registry = getResource(AdaScriptInterfaceRegistry.self) {
            return registry
        }
        let registry = AdaScriptInterfaceRegistry()
        insertResource(registry)
        return registry
    }
}

@MainActor
public enum Noise2DAdaScript {
    public static let descriptor = AdaScriptInterfaceDescriptor<ScriptNoise2D>(
        contract: .noise2D,
        makeAdapter: ScriptNoise2D.init
    )
}

/// A concrete Noise source backed by one AdaScript instance.
public final class ScriptNoise2D: Noise {
    private let invocation: AdaScriptInterfaceInvocation
    private let diagnostic = Mutex<AdaScriptInterfaceError?>(nil)

    init(_ invocation: AdaScriptInterfaceInvocation) {
        self.invocation = invocation
    }

    public var firstFailure: AdaScriptInterfaceError? { diagnostic.withLock { $0 } }

    public func sample(at point: Vector2, frequency: Double) -> Double {
        guard point.x.isFinite, point.y.isFinite, frequency.isFinite else {
            return .nan
        }
        return diagnostic.withLock { failure in
            guard failure == nil else {
                return .nan
            }
            do {
                let arguments: [ReflectedFieldValue] = [point.adaScriptValue, .double(frequency)]
                switch try invocation.call("sample", arguments: arguments) {
                case let .double(value): return value
                case let .int(value): return Double(value)
                default: throw AdaScriptInterfaceError.invalidResult(invocation.sourceContext(for: "sample"))
                }
            } catch {
                failure = error as? AdaScriptInterfaceError ?? .execution([String(describing: error)])
                return .nan
            }
        }
    }
}
@attached(peer, names: suffixed(AdaScript))
public macro AdaScriptInterface(id: String) = #externalMacro(
    module: "AdaEngineMacros",
    type: "AdaScriptInterfaceMacro"
)

public protocol AdaScriptInterfaceValue: Sendable {
    init(adaScriptValue: ReflectedFieldValue) throws
    var adaScriptValue: ReflectedFieldValue { get }
}

extension Int: AdaScriptInterfaceValue {
    public init(adaScriptValue: ReflectedFieldValue) throws {
        switch adaScriptValue {
        case let .int(value): self = value
        case let .double(value):
            guard let converted = Int(exactly: value) else { throw AdaScriptInterfaceError.invalidResult("Int") }
            self = converted
        default: throw AdaScriptInterfaceError.invalidResult("Int")
        }
    }
    public var adaScriptValue: ReflectedFieldValue { .int(self) }
}

extension Double: AdaScriptInterfaceValue {
    public init(adaScriptValue: ReflectedFieldValue) throws {
        switch adaScriptValue {
        case let .int(value): self = Double(value)
        case let .double(value): self = value
        default: throw AdaScriptInterfaceError.invalidResult("Float")
        }
    }
    public var adaScriptValue: ReflectedFieldValue { .double(self) }
}

extension Float: AdaScriptInterfaceValue {
    public init(adaScriptValue: ReflectedFieldValue) throws {
        self = Float(try Double(adaScriptValue: adaScriptValue))
    }
    public var adaScriptValue: ReflectedFieldValue { .double(Double(self)) }
}

extension Bool: AdaScriptInterfaceValue {
    public init(adaScriptValue: ReflectedFieldValue) throws {
        guard case let .bool(value) = adaScriptValue else { throw AdaScriptInterfaceError.invalidResult("Bool") }
        self = value
    }
    public var adaScriptValue: ReflectedFieldValue { .bool(self) }
}

extension String: AdaScriptInterfaceValue {
    public init(adaScriptValue: ReflectedFieldValue) throws {
        guard case let .string(value) = adaScriptValue else { throw AdaScriptInterfaceError.invalidResult("String") }
        self = value
    }
    public var adaScriptValue: ReflectedFieldValue { .string(self) }
}

extension Vector2: AdaScriptInterfaceValue {
    public init(adaScriptValue: ReflectedFieldValue) throws {
        guard case let .array(values) = adaScriptValue, values.count == 2 else { throw AdaScriptInterfaceError.invalidResult("Vector2") }
        self.init(try Float(adaScriptValue: values[0]), try Float(adaScriptValue: values[1]))
    }
    public var adaScriptValue: ReflectedFieldValue { .array([x.adaScriptValue, y.adaScriptValue]) }
}

extension Vector3: AdaScriptInterfaceValue {
    public init(adaScriptValue: ReflectedFieldValue) throws {
        guard case let .array(values) = adaScriptValue, values.count == 3 else { throw AdaScriptInterfaceError.invalidResult("Vector3") }
        self.init(try Float(adaScriptValue: values[0]), try Float(adaScriptValue: values[1]), try Float(adaScriptValue: values[2]))
    }
    public var adaScriptValue: ReflectedFieldValue { .array([x.adaScriptValue, y.adaScriptValue, z.adaScriptValue]) }
}
