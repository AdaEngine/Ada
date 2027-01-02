#if canImport(GravityAOT)
@_spi(Scripting) import AdaECS
import AdaInput
import AdaUtils
import GravityAOT

/// A scope belongs to one synchronous callback; pointers are never retained after it ends.
final class NativeCallbackScope {
    var isActive = true
    private let parent: NativeCallbackScope?
    private let entry: UInt64
    private var generation: UInt64 = 0

    init(parent: NativeCallbackScope? = nil) {
        self.parent = parent
        entry = parent?.generation ?? 0
    }

    func endEntry() { generation += 1 }

    func check() throws {
        guard isActive, parent?.isActive != false, (parent?.generation ?? 0) == entry else {
            throw AdaScriptError.invalidManifest("Native ECS capability is no longer valid")
        }
    }
}

final class NativeReadOnlyFields: NativeHostObject {
    private let values: [String: ReflectedFieldValue]
    init(_ values: [String: ReflectedFieldValue]) { self.values = values }
    func read(_ key: String) throws -> NativeValue? { values[key]?.nativeValue }
}

final class NativeSystemContext: NativeHostObject {
    private let scope: NativeCallbackScope
    private let deltaTime: Double
    private let entityID: Entity.ID?
    private let world: NativeWorldHost?
    private let assets: NativeAssetsHost?
    init(scope: NativeCallbackScope, deltaTime: Double, entityID: Entity.ID? = nil, world: NativeWorldHost? = nil, assets: NativeAssetsHost? = nil) {
        self.scope = scope
        self.deltaTime = deltaTime
        self.entityID = entityID
        self.world = world
        self.assets = assets
    }
    func read(_ key: String) throws -> NativeValue? {
        try scope.check()
        if key == "world", let world {
            return .host(world)
        }
        if key == "assets", let assets {
            return .host(assets)
        }
        if key == "deltaTime" {
            return .double(deltaTime)
        }
        if key == "entityID", let entityID {
            return .integer(Int64(entityID))
        }
        return nil
    }
}

/// One cursor per traversal, with no row or component allocation per entity.
/// The opaque iterator state is a traversal ID, independent of the row index.
final class NativeQueryHost: NativeHostObject {
    private struct Iteration {
        let id: UInt64
        let cursor: DynamicQueryCursor
        let scope: NativeCallbackScope
        let row: NativeQueryRow
    }

    private let cursor: DynamicQueryCursor
    private let scope: NativeCallbackScope
    private let slots: AdaScriptQuerySlots
    private let accesses: [AnnotatedComponentAccess]
    private var iterations: [Iteration] = []
    private var lastID: UInt64 = 0

    init(query: PreparedAnnotatedQuery, scope: NativeCallbackScope) {
        cursor = query.query.wrappedValue.makeCursor()
        self.scope = scope
        slots = query.slots
        accesses = query.componentAccesses
    }
    // See gravity_aot_try_query. Only a decline before traversal may fall back.
    func call(_ method: String, arguments: [NativeValue]) throws -> NativeValue? {
        try scope.check()
        guard iterations.isEmpty, method == "\u{1}query", arguments.count == 2,
              case let .string(descriptor) = arguments[0],
              case let .integer(fuel) = arguments[1], fuel > 0, fuel < Int64.max,
              let plan = slots.bind(descriptor) else { return nil }
        switch plan.program.run(on: cursor, fuel: fuel) {
        case .declined: return nil
        case .finished(let ticks): return .integer(ticks)
        case .invalid(let ticks, _): return .integer(-ticks)
        case .exhausted: return .integer(fuel + 1)
        }
    }

    func next(state: inout UInt64) throws -> NativeValue? {
        try scope.check()
        if state == 0 {
            let current = iterations.isEmpty ? cursor : cursor.makeIndependentCursor()
            current.reset()
            guard current.advance() else { return nil }
            lastID += 1
            state = lastID
            let lease = NativeCallbackScope(parent: scope)
            let row = NativeQueryRow(cursor: current, accesses: accesses, scope: lease)
            iterations.append(Iteration(id: state, cursor: current, scope: lease, row: row))
            return .host(row)
        }
        while let last = iterations.last, last.id > state {
            iterations.removeLast().scope.isActive = false
        }
        guard let current = iterations.last, current.id == state else {
            throw AdaScriptError.invalidManifest("lifetime.expired: start a new query iteration.")
        }
        try current.scope.check()
        guard current.cursor.advance() else {
            iterations.removeLast().scope.isActive = false
            return nil
        }
        return .host(current.row)
    }
}

final class NativeQueryRow: NativeHostObject {
    private let cursor: DynamicQueryCursor
    private let scope: NativeCallbackScope
    private let components: [String: NativeQueryComponent]
    init(cursor: DynamicQueryCursor, accesses: [AnnotatedComponentAccess], scope: NativeCallbackScope) {
        self.cursor = cursor
        self.scope = scope
        components = Dictionary(
            uniqueKeysWithValues: accesses.map {
                ($0.alias, NativeQueryComponent(cursor: cursor, access: $0, scope: scope))
            }
        )
    }
    func read(_ key: String) throws -> NativeValue? {
        try scope.check()
        if key == "id" {
            return .integer(Int64(cursor.entityID))
        }
        return components[key].map(NativeValue.host)
    }
}

final class NativeQueryComponent: NativeHostObject {
    private let cursor: DynamicQueryCursor
    private let access: AnnotatedComponentAccess
    private let scope: NativeCallbackScope
    init(cursor: DynamicQueryCursor, access: AnnotatedComponentAccess, scope: NativeCallbackScope) {
        self.cursor = cursor
        self.access = access
        self.scope = scope
    }
    func read(_ key: String) throws -> NativeValue? {
        try scope.check()
        guard let field = access.fields[key] else {
            return nil
        }
        return cursor.read(componentAt: access.componentIndex, field: field)?.nativeValue
    }
    func call(_ method: String, arguments: [NativeValue]) throws -> NativeValue? {
        try scope.check()
        do {
            guard let first = arguments.first, case .integer(let rawSlot) = first, let slot = Int(exactly: rawSlot) else {
                return nil
            }
            if method == "shader", arguments.count == 1 {
                let material = try ShaderGraphScriptComponent.material(cursor: cursor, index: access.componentIndex, slot: slot)
                let handle = ShaderGraphScriptHandle(material: material, writable: access.isWritable, isActive: { [scope] in scope.isActive })
                return .host(NativeShaderGraphHost(handle: handle))
            }
            if method == "assignShader", arguments.count == 2, case .string(let path) = arguments[1] {
                return .boolean(try ShaderGraphScriptComponent.assign(cursor: cursor, index: access.componentIndex, slot: slot, path: path, writable: access.isWritable))
            }
            return nil
        } catch {
            RuntimeLogStore.shared.append(level: "error", label: "AdaScript", message: "ShaderGraph: \(error)")
            return method == "assignShader" ? .boolean(false) : .null
        }
    }
    func write(_ key: String, value: NativeValue) throws -> Bool {
        try scope.check()
        guard access.isWritable, let field = access.fields[key], let value = value.literal?.reflected else {
            return false
        }
        return cursor.write(componentAt: access.componentIndex, field: field, value: value)
    }
}

struct NativePreparedResource: Sendable {
    enum Storage: Sendable {
        case reflected(DynamicResource, [String: ReflectedComponentField])
        case compiled(ResMut<AdaScriptNativeResources>, NativeResourceSchema)
        case input(Res<Input?>)
    }
    let propertyName: String
    let optional: Bool
    let storage: Storage
    var parameter: any SystemParameter {
        switch storage {
        case .reflected(let p, _): p
        case .compiled(let p, _): p
        case .input(let p): p
        }
    }
    func bridge(scope: NativeCallbackScope) throws -> NativeValue {
        switch storage {
        case .input(let parameter):
            if parameter.wrappedValue == nil && !optional {
                throw AdaScriptError.invalidManifest("Required Input resource is missing")
            }
            return parameter.wrappedValue.map { .host(NativeInputHost(input: $0, scope: scope)) } ?? .null
        case let .reflected(parameter, fields):
            if !parameter.isAvailable {
                if optional {
                    return .null
                }
                throw AdaScriptError.invalidManifest("Required native resource '\(propertyName)' is missing")
            }
            return .host(NativeReflectedResource(parameter: parameter, fields: fields, scope: scope))
        case let .compiled(parameter, schema):
            if parameter.wrappedValue.values[schema.identifier] == nil {
                if optional {
                    return .null
                }
                throw AdaScriptError.invalidManifest("Required compiled resource '\(schema.name)' is missing")
            }
            return .host(NativeCompiledResource(parameter: parameter, schema: schema, scope: scope))
        }
    }
}

final class NativeReflectedResource: NativeHostObject {
    private let parameter: DynamicResource
    private let fields: [String: ReflectedComponentField]
    private let scope: NativeCallbackScope
    init(parameter: DynamicResource, fields: [String: ReflectedComponentField], scope: NativeCallbackScope) {
        self.parameter = parameter
        self.fields = fields
        self.scope = scope
    }
    func read(_ key: String) throws -> NativeValue? {
        try scope.check()
        guard let field = fields[key] else {
            return nil
        }
        return parameter.read(field: field)?.nativeValue
    }
    func write(_ key: String, value: NativeValue) throws -> Bool {
        try scope.check()
        guard let field = fields[key], let value = value.literal?.reflected else {
            return false
        }
        return parameter.write(field: field, value: value)
    }
}

final class NativeCompiledResource: NativeHostObject {
    private var parameter: ResMut<AdaScriptNativeResources>
    private let schema: NativeResourceSchema
    private let scope: NativeCallbackScope
    init(parameter: ResMut<AdaScriptNativeResources>, schema: NativeResourceSchema, scope: NativeCallbackScope) {
        self.parameter = parameter
        self.schema = schema
        self.scope = scope
    }
    func read(_ key: String) throws -> NativeValue? {
        try scope.check()
        return parameter.wrappedValue.values[schema.identifier]?[key]?.nativeValue
    }
    func write(_ key: String, value: NativeValue) throws -> Bool {
        try scope.check()
        guard let defaultValue = schema.defaults[key], let value = value.literal?.reflected,
            nativeFieldCompatible(defaultValue, value)
        else { return false }
        parameter.wrappedValue.values[schema.identifier]?[key] = value
        return true
    }
}
func nativeFieldCompatible(_ current: ReflectedFieldValue, _ value: ReflectedFieldValue) -> Bool {
    switch (current, value) {
    case (.bool, .bool), (.int, .int), (.double, .double), (.string, .string): true
    default: false
    }
}
#endif
