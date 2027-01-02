/// Pre-bound scalar stores on the current query's columns. Descriptors are stable,
/// but no row, chunk pointer, or world reference survives a traversal.
package struct QueryFieldProgram: Sendable {
    package final class Slot: Sendable {
        let column: Int
        let field: ReflectedComponentField

        package init?(column: Int, field: ReflectedComponentField, writing: Bool) {
            guard column >= 0, field.kind == .float, unsafe field.readPointer != nil else {
                return nil
            }
            if writing {
                guard field.isWritable, unsafe field.writePointer != nil else {
                    return nil
                }
            }
            self.column = column
            self.field = field
        }

        func read(from cursor: DynamicQueryCursor) -> Double? {
            guard case let .double(value) = cursor.read(componentAt: column, field: field) else {
                return nil
            }
            return value
        }
    }

    package enum Operand: Sendable {
        case slot(Slot)
        case constant(Double)

        func read(from cursor: DynamicQueryCursor) -> Double? {
            switch self {
            case .slot(let slot): slot.read(from: cursor)
            case .constant(let value): value
            }
        }
    }

    package enum Operation: Sendable {
        case copy
        case add(Operand)
        case subtract(Operand)
        case multiply(Operand)
    }

    package struct Condition: Sendable {
        package enum Comparison: String, Sendable {
            case less = "<"
            case lessOrEqual = "<="
            case equal = "=="
            case notEqual = "!="
            case greater = ">"
            case greaterOrEqual = ">="
        }

        let left: Slot
        let comparison: Comparison
        let right: Operand

        package init(_ left: Slot, _ comparison: Comparison, _ right: Operand) {
            self.left = left
            self.comparison = comparison
            self.right = right
        }

        func matches(_ cursor: DynamicQueryCursor, unorderedIsLess: Bool) -> Bool? {
            guard let lhs = left.read(from: cursor), let rhs = right.read(from: cursor) else {
                return nil
            }
            switch comparison {
            case .less: return unorderedIsLess ? !(lhs >= rhs) : lhs < rhs
            case .lessOrEqual: return unorderedIsLess ? !(lhs > rhs) : lhs <= rhs
            case .equal: return lhs == rhs
            case .notEqual: return lhs != rhs
            case .greater: return lhs > rhs
            case .greaterOrEqual: return lhs >= rhs
            }
        }
    }

    // Shared by every row. Keeping the resolved descriptors out of the
    // associated-value payload prevents copies and ARC churn in the hot loop.
    package final class Store: Sendable {
        let destination: Slot
        let source: Slot
        let operation: Operation

        package init(destination: Slot, source: Slot, operation: Operation) {
            self.destination = destination
            self.source = source
            self.operation = operation
        }

        func apply(to cursor: DynamicQueryCursor, in world: World) -> Bool {
            guard let left = source.read(from: cursor) else {
                return false
            }
            let value: Double
            switch operation {
            case .copy:
                value = left
            case .add(let right):
                guard let operand = right.read(from: cursor) else {
                    return false
                }
                value = left + operand
            case .subtract(let right):
                guard let operand = right.read(from: cursor) else {
                    return false
                }
                value = left - operand
            case .multiply(let right):
                guard let operand = right.read(from: cursor) else {
                    return false
                }
                value = left * operand
            }
            return cursor.write(componentAt: destination.column, field: destination.field, value: .double(value), in: world)
        }
    }

    package enum Result: Equatable, Sendable {
        case declined
        case finished(ticks: Int64)
        case invalid(ticks: Int64, store: Int?)
        case exhausted
    }

    let stores: [Store]
    let payloads: [(column: Int, indices: [Int])]
    let condition: Condition?

    package init(stores: [Store], payloads: [Int: Set<Int>] = [:], condition: Condition? = nil) {
        self.stores = stores
        self.payloads = payloads.map { ($0.key, $0.value.sorted()) }
        self.condition = condition
    }

    /// One tick per attempted next, including the final unsuccessful attempt,
    /// exactly as in the ordinary native iterator. Never retry a failed store.
    package func run(on cursor: DynamicQueryCursor, fuel: Int64 = .max, unorderedIsLess: Bool = false) -> Result {
        cursor.execute(self, fuel: fuel, unorderedIsLess: unorderedIsLess)
    }
}
