import AdaECS

/// Resolves a component from an entity or its nearest ancestor, visiting each entity once.
struct Model3DInheritedValues<Value> {
    let values: [Entity.ID: Value]
    private var resolved: [Entity.ID: Value?] = [:]

    init(_ values: [Entity.ID: Value]) {
        self.values = values
    }

    mutating func value(for id: Entity.ID, parents: [Entity.ID: Entity.ID]) -> Value? {
        if values.isEmpty {
            return nil
        }
        if let value = resolved[id] {
            return value
        }
        // A provisional value also bounds malformed cyclic hierarchies.
        resolved[id] = .some(nil)
        let value = values[id] ?? parents[id].flatMap { self.value(for: $0, parents: parents) }
        resolved[id] = .some(value)
        return value
    }
}
