@_spi(Scripting) import AdaECS
import Synchronization

/// One cache per prepared query. Rebinding in another world or reloading a script
/// always creates a fresh cache. Immutable plans only contain field descriptors.
final class AdaScriptQuerySlots: Sendable {
    struct Bound: Sendable {
        let program: QueryFieldProgram
        let destinations: [String]
        let aliases: [String]
        let fields: [String]
    }

    private enum Binding: Sendable {
        case bound(Bound)
        case iterator

        var plan: Bound? {
            guard case let .bound(plan) = self else {
                return nil
            }
            return plan
        }
    }

    let accesses: [AnnotatedComponentAccess]
    private let cache = Mutex<[String: Binding]>([:])

    init(accesses: [AnnotatedComponentAccess]) {
        self.accesses = accesses
    }

    func bind(_ descriptor: String) -> Bound? {
        guard descriptor.utf8.count < 2048 else {
            return nil
        }
        return cache.withLock { cache in
            if let binding = cache[descriptor] {
                return binding.plan
            }
            let plan = Self.resolve(descriptor, accesses: accesses)
            if cache.count < 32 {
                cache[descriptor] = plan.map(Binding.bound) ?? .iterator
            }
            return plan
        }
    }

    /// Version 1 stores are "destination source [operator operand]". Field paths
    /// contain the row alias and key. Constants carry their exact binary64 bits.
    /// An optional leading "? field comparison operand" guards the whole group.
    /// The compiler requests an optimization, never additional read/write rights.
    private static func resolve(_ descriptor: String, accesses: [AnnotatedComponentAccess]) -> Bound? {
        var aliases = Set<String>()
        var fields = Set<String>()
        var payloads: [Int: Set<Int>] = [:]
        func slot(_ path: Substring, writing: Bool = false) -> QueryFieldProgram.Slot? {
            let parts = path.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty,
                  let access = accesses.first(where: { $0.alias == parts[0] }),
                  !writing || access.isWritable,
                  let field = access.fields[String(parts[1])] else {
                return nil
            }
            switch access.storage {
            case .native: break
            case .opaque: return nil
            case .payload(let indices):
                guard let index = indices[field.key] else {
                    return nil
                }
                payloads[access.componentIndex, default: []].insert(index)
            }
            aliases.insert(access.alias)
            fields.insert(field.key)
            return QueryFieldProgram.Slot(column: access.componentIndex, field: field, writing: writing)
        }

        func operand(_ text: Substring) -> QueryFieldProgram.Operand? {
            if text.first == "#" {
                guard text.utf8.count == 17, let bits = UInt64(text.dropFirst(), radix: 16) else {
                    return nil
                }
                let value = Double(bitPattern: bits)
                return value.isFinite ? .constant(value) : nil
            }
            return slot(text).map(QueryFieldProgram.Operand.slot)
        }

        let parts = descriptor.split(separator: ";", omittingEmptySubsequences: false)
        guard parts.first == "1", (2...34).contains(parts.count) else {
            return nil
        }
        var condition: QueryFieldProgram.Condition?
        var instructions = parts.dropFirst()
        if let first = instructions.first, first.hasPrefix("? ") {
            let tokens = first.split(separator: " ", omittingEmptySubsequences: false)
            guard tokens.count == 4, let left = slot(tokens[1]),
                  let comparison = QueryFieldProgram.Condition.Comparison(rawValue: String(tokens[2])),
                  let right = operand(tokens[3]) else { return nil }
            condition = .init(left, comparison, right)
            instructions = instructions.dropFirst()
        }
        guard (1...32).contains(instructions.count) else {
            return nil
        }
        var stores: [QueryFieldProgram.Store] = []
        var destinations: [String] = []
        for instruction in instructions {
            let tokens = instruction.split(separator: " ", omittingEmptySubsequences: false)
            guard tokens.count == 2 || tokens.count == 4,
                  let destination = slot(tokens[0], writing: true),
                  let source = slot(tokens[1]) else { return nil }
            let operation: QueryFieldProgram.Operation
            if tokens.count == 2 {
                operation = .copy
            } else {
                guard let rhs = operand(tokens[3]) else {
                    return nil
                }
                switch tokens[2] {
                case "+": operation = .add(rhs)
                case "-": operation = .subtract(rhs)
                case "*": operation = .multiply(rhs)
                default: return nil
                }
            }
            stores.append(.init(destination: destination, source: source, operation: operation))
            destinations.append(String(tokens[0]))
        }
        return Bound(
            program: .init(stores: stores, payloads: payloads, condition: condition),
            destinations: destinations,
            aliases: Array(aliases),
            fields: Array(fields)
        )
    }
}
