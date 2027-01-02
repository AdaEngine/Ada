@_spi(Scripting) import AdaECS
@_spi(Internal) import Gravity

extension AnnotatedGravityRuntimeDelegate: GravityQueryProgramDelegate {
    func executeQuery(_ descriptor: String, on receiver: GSValue) -> GravityQueryResult {
        guard receiver.hasOriginalQueryIterator(on: AnnotatedGravityQueryBridge.runtimeName) else {
            return .declined
        }
        return receiver.toObjectOf(AnnotatedGravityQueryBridge.self)?.execute(descriptor) ?? .declined
    }
}

/// Access is serialized by AdaScriptRuntimeCoordinator while a callback is active.
final class AnnotatedGravityQueryLease: @unchecked Sendable {
    var isActive = true
}

@GSExportable("AdaQuery")
final class AnnotatedGravityQueryBridge: @unchecked Sendable, AdaScriptNonSendableBridge, GravityGCTraceable {
    private let cursor: DynamicQueryCursor
    private var fallbackRow: GSValue?
    private let componentAccesses: [AnnotatedComponentAccess]
    private let slots: AdaScriptQuerySlots
    // Like a GSValue, this bridge is accessed by its owning VM.
    private unowned let virtualMachine: GravityVirtualMachine
    private var nextIteratorID = 0
    private var primary: Iteration?
    private var iterations: [Int: Iteration] = [:]
    @GSExportableIgnore
    private(set) var isIterating = false
    private let lease: AnnotatedGravityQueryLease
    private let reportDiagnostic: @Sendable (String) -> Void

    private struct Iteration {
        let token: Int
        let cursor: DynamicQueryCursor
        let lease: AnnotatedGravityQueryLease
        let row: GSValue
    }

    @GSExportableIgnore
    static func make(
        query: PreparedAnnotatedQuery,
        reportDiagnostic: @escaping @Sendable (String) -> Void,
        virtualMachine: GravityVirtualMachine
    ) -> AnnotatedGravityQueryBridge {
        AnnotatedGravityQueryBridge(
            query: query,
            reportDiagnostic: reportDiagnostic,
            virtualMachine: virtualMachine
        )
    }

    private init(
        query: PreparedAnnotatedQuery,
        reportDiagnostic: @escaping @Sendable (String) -> Void,
        virtualMachine: GravityVirtualMachine
    ) {
        self.cursor = query.query.wrappedValue.makeCursor()
        self.componentAccesses = query.componentAccesses
        self.slots = query.slots
        self.virtualMachine = virtualMachine
        self.lease = AnnotatedGravityQueryLease()
        self.reportDiagnostic = reportDiagnostic
    }

    @GSExportableIgnore
    func execute(_ descriptor: String) -> GravityQueryResult {
        // object_load / object_store consult the actual VM class hierarchy
        // before asking the bridge for an undefined property. Keep that order.
        guard lease.isActive, !isIterating, let plan = slots.bind(descriptor),
              !virtualMachine.hasBridgeMember(in: plan.aliases, on: AnnotatedGravityQueryRow.runtimeName),
              !virtualMachine.hasBridgeMember(in: plan.fields, on: AnnotatedGravityComponentView.runtimeName) else {
            return .declined
        }
        isIterating = true
        defer { isIterating = false }
        // Gravity's Float.cmp returns -1 for unordered values. Native exports
        // use C's ordered comparisons instead. Preserve each backend's NaN rules.
        switch plan.program.run(on: cursor, unorderedIsLess: true) {
        case .declined: return .declined
        case .finished:
            // Preserve the token sequence observed by later manual iterations.
            nextIteratorID += 1
            return .finished
        case .invalid(_, let index):
            reportDiagnostic(index.map { "Invalid value for '\(plan.destinations[$0])'" } ?? "Unreadable field in query condition")
            return .failed
        case .exhausted: return .failed
        }
    }

    func iterate(_ previous: GSValue) -> GSValue {
        let token: Int?
        if previous.isNull || previous.isUndefined {
            token = nil
        } else if previous.isInteger, let identifier = Int(exactly: previous.toInteger) {
            token = identifier
        } else {
            reportDiagnostic(lease.isActive ? "Invalid query iterator" : "Query capability is no longer valid")
            return GSValue(boolean: false, in: virtualMachine)
        }
        guard let result = advance(token) else {
            return GSValue(boolean: false, in: virtualMachine)
        }
        return GSValue(integer: result, in: virtualMachine)
    }

    @GSExportableIgnore
    func advance(_ token: Int?) -> Int? {
        guard lease.isActive else {
            reportDiagnostic("Query capability is no longer valid")
            return nil
        }
        guard let iteratorID = token else {
            nextIteratorID += 1
            let iteratorID = nextIteratorID
            let independent = cursor.makeIndependentCursor()
            // Empty optional queries need no foreign row or component wrappers.
            guard independent.advance() else {
                return nil
            }
            let rowLease = AnnotatedGravityQueryLease()
            let iteration = Iteration(
                token: iteratorID,
                cursor: independent,
                lease: rowLease,
                row: GSValue(object: AnnotatedGravityQueryRow.make(
                    cursor: independent,
                    componentAccesses: componentAccesses,
                    lease: rowLease,
                    reportDiagnostic: reportDiagnostic,
                    virtualMachine: virtualMachine
                ), in: virtualMachine)
            )
            if primary == nil {
                primary = iteration
            } else {
                iterations[iteratorID] = iteration
            }
            isIterating = true
            return iteratorID
        }
        // The common traversal needs no hash table access. Nested traversals
        // continue to own independent rows and cursors until the lease ends.
        if let primary, primary.token == iteratorID {
            for id in iterations.keys where id > iteratorID {
                iterations.removeValue(forKey: id)?.lease.isActive = false
            }
            guard primary.cursor.advance() else {
                primary.lease.isActive = false
                self.primary = nil
                isIterating = !iterations.isEmpty
                return nil
            }
            return iteratorID
        }
        // A nested loop may have stopped on break without another iterate.
        // Resuming its parent retires the dependent views before advancing.
        if iterations.count > 1 {
            for id in iterations.keys where id > iteratorID {
                iterations.removeValue(forKey: id)?.lease.isActive = false
            }
        }
        guard let iteration = iterations[iteratorID], iteration.cursor.advance() else {
            iterations.removeValue(forKey: iteratorID)?.lease.isActive = false
            isIterating = primary != nil || !iterations.isEmpty
            return nil
        }
        // This token identifies the traversal, not its row number. A nested loop
        // (including one exited with break) cannot overwrite the outer cursor.
        return iteratorID
    }

    func next(_ iteratorID: Int) -> GSValue {
        if let primary, primary.token == iteratorID {
            return primary.row
        }
        if let row = iterations[iteratorID]?.row {
            return row
        }
        if let fallbackRow {
            return fallbackRow
        }
        let expired = AnnotatedGravityQueryLease()
        expired.isActive = false
        let row = GSValue(object: AnnotatedGravityQueryRow.make(
            cursor: cursor,
            componentAccesses: componentAccesses,
            lease: expired,
            reportDiagnostic: reportDiagnostic,
            virtualMachine: virtualMachine
        ), in: virtualMachine)
        fallbackRow = row
        return row
    }

    @GSExportableIgnore
    func traceGravityValues(_ visit: (GSValue) -> Void) {
        if let primary { visit(primary.row) }
        for iteration in iterations.values { visit(iteration.row) }
        if let fallbackRow { visit(fallbackRow) }
    }

    @GSExportableIgnore
    func endEntry() {
        primary?.lease.isActive = false
        primary = nil
        for iteration in iterations.values { iteration.lease.isActive = false }
        iterations.removeAll(keepingCapacity: true)
        isIterating = false
    }

    @GSExportableIgnore
    func invalidate() {
        lease.isActive = false
        endEntry()
    }
}

@GSExportable("AdaQueryRow")
final class AnnotatedGravityQueryRow: @unchecked Sendable, AdaScriptNonSendableBridge, GravityGCTraceable {
    private var componentValues: [String: GSValue] = [:]
    var id: Int {
        guard lease.isActive else {
            reportDiagnostic("Query row is no longer valid")
            return -1
        }
        return cursor.entityID
    }

    private let componentViews: [String: AnnotatedGravityComponentView]
    private let cursor: DynamicQueryCursor
    private let reportDiagnostic: @Sendable (String) -> Void
    private unowned let virtualMachine: GravityVirtualMachine
    private let lease: AnnotatedGravityQueryLease

    @GSExportableIgnore
    static func make(
        cursor: DynamicQueryCursor,
        componentAccesses: [AnnotatedComponentAccess],
        lease: AnnotatedGravityQueryLease,
        reportDiagnostic: @escaping @Sendable (String) -> Void,
        virtualMachine: GravityVirtualMachine
    ) -> AnnotatedGravityQueryRow {
        AnnotatedGravityQueryRow(
            cursor: cursor,
            componentAccesses: componentAccesses,
            lease: lease,
            reportDiagnostic: reportDiagnostic,
            virtualMachine: virtualMachine
        )
    }

    private init(
        cursor: DynamicQueryCursor,
        componentAccesses: [AnnotatedComponentAccess],
        lease: AnnotatedGravityQueryLease,
        reportDiagnostic: @escaping @Sendable (String) -> Void,
        virtualMachine: GravityVirtualMachine
    ) {
        self.cursor = cursor
        self.reportDiagnostic = reportDiagnostic
        self.virtualMachine = virtualMachine
        self.lease = lease
        self.componentViews = Dictionary(
            uniqueKeysWithValues: componentAccesses.map { access in
                (
                    access.alias,
                    AnnotatedGravityComponentView.make(
                        cursor: cursor,
                        access: access,
                        lease: lease,
                        reportDiagnostic: reportDiagnostic,
                        virtualMachine: virtualMachine
                    )
                )
            }
        )
    }

    func get(_ component: String, _ field: String) -> GSValue {
        guard lease.isActive else {
            reportDiagnostic("Query row is no longer valid")
            return GSValue(nullIn: virtualMachine)
        }
        guard let componentView = componentViews[component] else {
            reportDiagnostic("Unknown query component alias '\(component)'")
            return GSValue(nullIn: virtualMachine)
        }
        return componentView.get(field)
    }

    @discardableResult
    func set(_ component: String, _ field: String, _ value: GSValue) -> Bool {
        guard lease.isActive else {
            reportDiagnostic("Query row is no longer valid")
            return false
        }
        guard let componentView = componentViews[component] else {
            reportDiagnostic("Unknown query component alias '\(component)'")
            return false
        }
        return componentView.set(field, value)
    }

    func component(named alias: String) -> AnnotatedGravityComponentView? {
        guard lease.isActive else {
            reportDiagnostic("Query row is no longer valid")
            return nil
        }
        return componentViews[alias]
    }

    /// The row's component for `alias` as a script value: the component view, or `null` for an optional
    /// component this row does not have. `nil` when the row has no such property.
    func componentValue(named alias: String) -> GSValue? {
        guard let view = component(named: alias) else {
            return nil
        }
        guard view.isPresent else {
            return GSValue(nullIn: virtualMachine)
        }
        if let cached = componentValues[alias] {
            return cached
        }
        let value = GSValue(object: view, in: virtualMachine)
        componentValues[alias] = value
        return value
    }

    @GSExportableIgnore
    func traceGravityValues(_ visit: (GSValue) -> Void) {
        for value in componentValues.values { visit(value) }
    }
}

@GSExportable("AdaComponent")
final class AnnotatedGravityComponentView: @unchecked Sendable, AdaScriptNonSendableBridge {
    private let access: AnnotatedComponentAccess
    private let cursor: DynamicQueryCursor
    private let reportDiagnostic: @Sendable (String) -> Void
    private unowned let virtualMachine: GravityVirtualMachine
    private let lease: AnnotatedGravityQueryLease

    @GSExportableIgnore
    static func make(
        cursor: DynamicQueryCursor,
        access: AnnotatedComponentAccess,
        lease: AnnotatedGravityQueryLease,
        reportDiagnostic: @escaping @Sendable (String) -> Void,
        virtualMachine: GravityVirtualMachine
    ) -> AnnotatedGravityComponentView {
        AnnotatedGravityComponentView(
            cursor: cursor,
            access: access,
            lease: lease,
            reportDiagnostic: reportDiagnostic,
            virtualMachine: virtualMachine
        )
    }

    private init(
        cursor: DynamicQueryCursor,
        access: AnnotatedComponentAccess,
        lease: AnnotatedGravityQueryLease,
        reportDiagnostic: @escaping @Sendable (String) -> Void,
        virtualMachine: GravityVirtualMachine
    ) {
        self.cursor = cursor
        self.access = access
        self.reportDiagnostic = reportDiagnostic
        self.virtualMachine = virtualMachine
        self.lease = lease
    }

    @GSExportableIgnore
    var isPresent: Bool { cursor.isPresent(componentAt: access.componentIndex) }

    func shader(_ slot: Int) -> GSValue {
        do {
            guard lease.isActive else { throw ShaderGraphScriptError.expired }
            let material = try ShaderGraphScriptComponent.material(cursor: cursor, index: access.componentIndex, slot: slot)
            let handle = ShaderGraphScriptHandle(material: material, writable: access.isWritable, isActive: { [lease] in lease.isActive })
            let bridge = AdaScriptShaderGraphBridge.make(handle: handle, virtualMachine: virtualMachine, reportDiagnostic: reportDiagnostic)
            return GSValue(object: bridge, in: virtualMachine)
        } catch { reportDiagnostic("ShaderGraph: \(error)"); return GSValue(nullIn: virtualMachine) }
    }

    func assignShader(_ slot: Int, _ path: String) -> Bool {
        do {
            guard lease.isActive else { throw ShaderGraphScriptError.expired }
            return try ShaderGraphScriptComponent.assign(cursor: cursor, index: access.componentIndex, slot: slot, path: path, writable: access.isWritable)
        } catch { reportDiagnostic("ShaderGraph: \(error)"); return false }
    }

    func get(_ fieldName: String) -> GSValue {
        unsafe GSValue(value: readField(fieldName), in: virtualMachine)
    }

    @GSExportableIgnore
    func readField(_ fieldName: String) -> gravity_value_t {
        guard lease.isActive else {
            reportDiagnostic("Component view is no longer valid")
            return unsafe gravity_value_from_null()
        }
        guard
            let field = access.fields[fieldName],
            let value = cursor.read(componentAt: access.componentIndex, field: field)
        else {
            reportDiagnostic("Unknown or unreadable field '\(access.alias).\(fieldName)'")
            return unsafe gravity_value_from_null()
        }
        return unsafe AnnotatedGravityValueBridge.makeRawValue(
            value,
            virtualMachine: virtualMachine
        )
    }

    @discardableResult
    func set(_ fieldName: String, _ value: GSValue) -> Bool {
        unsafe writeField(fieldName, value.value)
    }

    @GSExportableIgnore
    func writeField(_ fieldName: String, _ value: gravity_value_t) -> Bool {
        guard lease.isActive else {
            reportDiagnostic("Component view is no longer valid")
            return false
        }
        guard let field = access.fields[fieldName] else {
            reportDiagnostic("Unknown field '\(access.alias).\(fieldName)'")
            return false
        }
        guard access.isWritable else {
            reportDiagnostic("Component '\(access.alias)' is read-only in this system; the script's access analysis found no write to it")
            return false
        }
        guard
            let fieldValue = unsafe AnnotatedGravityValueBridge.makeReflectedFieldValue(value),
            cursor.write(componentAt: access.componentIndex, field: field, value: fieldValue)
        else {
            reportDiagnostic("Invalid value for '\(access.alias).\(fieldName)'")
            return false
        }
        return true
    }
}
