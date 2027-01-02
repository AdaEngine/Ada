//
//  EnvironmentValues.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 30.05.2025.
//

import Foundation
import Synchronization

@attached(accessor)
@attached(peer, names: prefixed(__Key_))
public macro Entry() = #externalMacro(module: "AdaEngineMacros", type: "EntryMacro")

/// A key for accessing values in the environment.
///
/// You can create custom environment values by extending the ``EnvironmentValues`` structure with new properties.
/// First declare a new environment key type and specify a value for the required defaultValue property:
///
/// ```swift
/// private struct MyEnvironmentKey: EnvironmentKey {
///     static let defaultValue: String = "Default value"
/// }
/// ```
///
/// Then use the key to define a new environment value property:
/// ```swift
/// extension EnvironmentValues {
///     var myCustomValue: String {
///         get { self[MyEnvironmentKey.self] }
///         set { self[MyEnvironmentKey.self] = newValue }
///     }
/// }
/// ```
///
/// Clients of your environment value never use the key directly. Instead, they use the key path of your
/// custom environment value property. To set the environment value for a view and all its subviews,
/// add the ``View/environment(_:_:)`` view modifier to that view:
///
/// ```swift
/// MyView()
///    .environment(\.myCustomValue, "Another string")
/// ```
///
/// To read the value from inside MyView or one of its descendants, use the ``Environment`` property wrapper:
///
/// ```swift
/// struct MyView: View {
///     @Environment(\.myCustomValue) var customValue: String
///
///     var body: some View {
///         Text(customValue) // Displays "Another string".
///     }
/// }
/// ```
public protocol EnvironmentKey {
    associatedtype Value: Sendable

    static var defaultValue: Value { get }
}

/// Collects environment keys within one task-local view-property initialization.
package final class EnvironmentKeyAccessRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var keys = Set<ObjectIdentifier>()

    package init() {}

    package func record(_ key: ObjectIdentifier) {
        lock.withLock { _ = keys.insert(key) }
    }

    package var capturedKeys: Set<ObjectIdentifier> {
        lock.withLock { keys }
    }
}

/// A collection of environment values propagated through a view hierarchy.
///
/// AdaEngine exposes a collection of values to your app’s views in an EnvironmentValues structure.
/// To read a value from the structure, declare a property using the ``Environment`` property wrapper
/// and specify the value’s key path.
/// For example, you can read the current scale factor:
///
/// ```swift
/// @ViewEnvironment(\.scaleFactor) private var scaleFactor
/// ```
///
/// You can set or override some values using the ``View/environment(_:_:)`` view modifier:
///
/// ```swift
/// MyView()
///     .environment(\.scaleFactor, 2)
/// ```
///
/// Create a custom environment value by declaring a new property in an extension to the environment values structure and applying the ``Entry()`` macro to the variable declaration:
///
/// ```swift
/// extension EnvironmentValues {
///     @Entry var myCustomValue: String = "Default value"
/// }
/// ```
///
/// Also recommended using extensions for view to modify your environment value:
///
/// ```swift
/// extension View {
///     func myCustomValue(_ myCustomValue: String) -> some View {
///         environment(\.myCustomValue, myCustomValue)
///     }
/// }
/// ```
public struct EnvironmentValues: Sendable {
    /// A copied assignment can be compared without unboxing its value, even
    /// when other keys changed. An independent assignment must still use ==.
    private struct StoredValue: Sendable {
        let payload: Payload
        let fingerprint: Int
        let assignment: UInt64

        func matches(_ other: Self) -> Bool {
            assignment == other.assignment
                || (fingerprint == other.fingerprint && payload.matches(other.payload))
        }
    }

    /// Each view replaces the same inherited key (its view proxy). Keeping
    /// the last write separate lets all those descendants share the map.
    /// A new leaf belongs to a single map snapshot, even after a merge.
    private final class Leaf: Sendable {
        let key: ObjectIdentifier
        let entry: StoredValue

        init(_ entry: StoredValue, for key: ObjectIdentifier) {
            self.key = key
            self.entry = entry
        }
    }

    private var values: [ObjectIdentifier: StoredValue] = [:]
    private var leaf: Leaf?
    private var keyCount: Int { values.count + (leaf == nil ? 0 : 1) }

    @inline(__always)
    private func entry(for key: ObjectIdentifier) -> StoredValue? {
        if let stored = values[key] {
            return stored
        }
        guard let leaf, leaf.key == key else {
            return nil
        }
        return leaf.entry
    }

    private func fingerprint(for key: ObjectIdentifier) -> Int? {
        if let leaf, leaf.key == key {
            return leaf.entry.fingerprint
        }
        return values[key]?.fingerprint
    }

    private static let assignmentCounter = Atomic<UInt64>(0)

    private static func nextAssignment() -> UInt64 {
        assignmentCounter.add(1, ordering: .relaxed).newValue
    }

    /// Monotonically increasing counter — bumped on every mutation.
    /// Used by nodes to detect stale caches without comparing dictionaries.
    public private(set) var version: UInt64 = 0

    /// Incremental fingerprint of stored environment values.
    /// Used together with `version` because independently-created snapshots can have
    /// equal local versions while carrying different values.
    package private(set) var environmentHash: Int = 0

    /// Keys that changed in the most recent mutation batch.
    /// Cleared and rebuilt each time a new mutation starts from version `version - 1`.
    public private(set) var changedKeys: Set<ObjectIdentifier> = []

    /// Creates an environment values instance.
    public init() {}

    /// Scoped to the task building an `@Environment` property so another
    /// scheduler cannot mutate its capture set concurrently.
    @TaskLocal package static var _recordKeyAccess: EnvironmentKeyAccessRecorder?

    /// Accesses the environment value associated with a custom key.
    public subscript<K: EnvironmentKey>(_ type: K.Type) -> K.Value {
        get {
            Self._recordKeyAccess?.record(ObjectIdentifier(type))
            return (entry(for: ObjectIdentifier(type))?.payload.value as? K.Value) ?? K.defaultValue
        }
        set {
            assign(Payload(newValue), for: ObjectIdentifier(type))
        }
    }

    /// The caller already knows this key's concrete value is hashable.
    /// Use the same assignment identity and fingerprint as the subscript.
    package mutating func assignHashable<K: EnvironmentKey>(_ value: K.Value, for type: K.Type)
    where K.Value: Hashable {
        assign(.hashable(value), for: ObjectIdentifier(type))
    }

    private mutating func assign(_ payload: Payload, for id: ObjectIdentifier) {
        let assignment = Self.nextAssignment()
        let fingerprint = payload.fingerprint(for: id, assignment: assignment)
        store(StoredValue(payload: payload, fingerprint: fingerprint, assignment: assignment), for: id)
    }

    @_spi(Internal)
    public mutating func merge(_ newValue: Self) {
        if leaf === newValue.leaf {
            return
        }
        for (key, entry) in newValue.values {
            store(entry, for: key)
        }
        if let last = newValue.leaf {
            store(last.entry, for: last.key)
        }
    }

    private mutating func store(_ entry: StoredValue, for key: ObjectIdentifier) {
        let old: StoredValue?
        if let leaf, leaf.key == key {
            old = leaf.entry
        } else {
            old = values.removeValue(forKey: key)
            if let leaf {
                values[leaf.key] = leaf.entry
            }
        }

        // A fresh assignment can be equal yet carry a different concrete value.
        leaf = Leaf(entry, for: key)
        if let old, old.matches(entry) {
            return
        }
        environmentHash ^= (old?.fingerprint ?? 0) ^ entry.fingerprint
        version &+= 1
        if !changedKeys.contains(key) {
            changedKeys.insert(key)
        }
    }

    /// Returns true if any key in `ids` has a different stored value between `self` and `other`.
    /// Used by subscription filtering in `ViewNode.updateEnvironment` to skip rebuilds
    /// when none of the keys a storage subscribes to actually changed.
    package func hasChangedValues(forKeyIDs ids: Set<ObjectIdentifier>, comparedTo old: Self) -> Bool {
        if leaf === old.leaf {
            return false
        }
        for id in ids {
            switch (entry(for: id), old.entry(for: id)) {
            case (nil, nil): continue
            case let (current?, previous?) where current.matches(previous): continue
            default: return true
            }
        }
        return false
    }

    /// Checks the local version and the values, including values with partial hashes.
    /// Draw caches use this strict form.
    package func hasSameSnapshot(as other: Self) -> Bool {
        version == other.version && hasEquivalentValues(as: other)
    }

    /// Whether both environments hold the same values, by the rules the setter uses to detect a change.
    ///
    /// Equal values reached through different mutations, such as an environment passed through rebuilt
    /// views, are equivalent even though their versions differ. Hashable values compare with `==`,
    /// references by identity, and any other value only as a copy of the same assignment: it gets a new
    /// fingerprint each time it is assigned. Reassigning the same reference is not a change.
    package func hasEquivalentValues(as other: Self) -> Bool {
        if leaf === other.leaf {
            return true
        }
        guard environmentHash == other.environmentHash, keyCount == other.keyCount else {
            return false
        }
        return matches(other, ignoring: nil)
    }

    /// Compare without copying and mutating either dictionary. A missing
    /// value and a stored value for the excluded key are equivalent.
    package func hasEquivalentValues(as other: Self, ignoringKeyID id: ObjectIdentifier) -> Bool {
        if leaf === other.leaf {
            return true
        }
        let lhs = fingerprint(for: id)
        let rhs = other.fingerprint(for: id)
        guard environmentHash ^ (lhs ?? 0) == other.environmentHash ^ (rhs ?? 0),
            keyCount - (lhs == nil ? 0 : 1) == other.keyCount - (rhs == nil ? 0 : 1) else {
            return false
        }
        return matches(other, ignoring: id)
    }

    private func matches(_ other: Self, ignoring ignored: ObjectIdentifier?) -> Bool {
        if let leaf, leaf.key != ignored {
            guard let candidate = other.entry(for: leaf.key), leaf.entry.matches(candidate) else {
                return false
            }
        }
        for (key, entry) in values where key != ignored {
            // Most keys live in both maps. An override can be stored in
            // different positions when the two branches wrote keys in a different order.
            if let candidate = other.values[key] {
                guard entry.matches(candidate) else {
                    return false
                }
            } else {
                guard let last = other.leaf, last.key == key, entry.matches(last.entry) else {
                    return false
                }
            }
        }
        return true
    }

    package mutating func ensureVersionDiffers(from oldVersion: UInt64) {
        if version == oldVersion {
            version &+= 1
        }
    }
}

extension EnvironmentValues {
    /// Classify once, even when a value is compared by many descendants.
    /// Keep the original value and its Sendable constraint through type erasure.
    private enum Payload: Sendable {
        case hashable(any Hashable & Sendable)
        case erased(any Sendable)
        case other(any Sendable, ObjectIdentifier?)

        init(_ value: some Sendable) {
            if let probe = HashableProbe(value: value) as? any HashableProjection {
                self = .hashable(probe.projected)
            } else if value is AnyHashable {
                // The declared type of an existential key can erase Hashable.
                self = .erased(value)
            } else {
                self = .other(value, EnvironmentValues.objectIdentifierIfReference(value))
            }
        }

        var value: any Sendable {
            switch self {
            case .hashable(let value): value
            case .erased(let value), .other(let value, _): value
            }
        }

        func matches(_ other: Self) -> Bool {
            switch (self, other) {
            case let (.hashable(lhs), .hashable(rhs)):
                lhs.matchesEnvironmentValue(rhs)
            case (.erased, .erased), (.erased, .hashable), (.hashable, .erased):
                (value as? AnyHashable) == (other.value as? AnyHashable)
            case let (.other(_, lhs?), .other(_, rhs?)):
                lhs == rhs
            default:
                false
            }
        }

        func fingerprint(for id: ObjectIdentifier, assignment: UInt64) -> Int {
            var hasher = Hasher()
            hasher.combine(id)
            switch self {
            case .hashable(let value):
                hasher.combine(0)
                hasher.combine(AnyHashable(value))
            case .erased(let value):
                hasher.combine(0)
                if let hashable = value as? AnyHashable {
                    hasher.combine(hashable)
                }
            case .other(_, let objectID?):
                hasher.combine(1)
                hasher.combine(objectID)
            case .other:
                // A closure or opaque value can only match a copy of this assignment.
                hasher.combine(2)
                hasher.combine(assignment)
            }
            return hasher.finalize()
        }
    }

    private static func objectIdentifierIfReference(_ value: some Sendable) -> ObjectIdentifier? {
        objectIdentifierIfReference(value as Any)
    }

    private static func objectIdentifierIfReference(_ value: Any) -> ObjectIdentifier? {
        let mirror = Mirror(reflecting: value)
        if mirror.displayStyle == .optional {
            guard let wrapped = mirror.children.first?.value else {
                return nil
            }
            return objectIdentifierIfReference(wrapped)
        }

        guard mirror.displayStyle == .class else {
            return nil
        }

        return ObjectIdentifier(value as AnyObject)
    }
}

// Swift cannot test a marker protocol such as Sendable in a dynamic cast.
// The conditional conformance tests only Hashable on an already Sendable value.
private struct HashableProbe<Value: Sendable> {
    let value: Value
}

private protocol HashableProjection {
    var projected: any Hashable & Sendable { get }
}

extension HashableProbe: HashableProjection where Value: Hashable {
    var projected: any Hashable & Sendable { value }
}

private extension Hashable {
    func matchesEnvironmentValue(_ other: any Hashable) -> Bool {
        if type(of: other) == Self.self, let typed = other as? Self {
            return self == typed
        }
        // An existential key can contain different but equivalent numeric types.
        return AnyHashable(self) == AnyHashable(other)
    }
}

extension EnvironmentValues {
    @TaskLocal package static var current = EnvironmentValues()
}

/// Updates the current environment for the duration of an asynchronous operation.
public func withEnvironmentValues<T>(
    _ updateValues: @Sendable (inout EnvironmentValues) -> Void,
    operation: () async throws -> T
) async rethrows -> T {
    var current = EnvironmentValues.current
    updateValues(&current)
    return try await EnvironmentValues.$current.withValue(current) {
        try await operation()
    }
}

extension EnvironmentValues {
    @Entry public var context: EnvironmentContext = .runtime
}

public enum EnvironmentContext: Sendable {
    /// This context is automatically inferred when running code from an XCTestCase or Swift Testing.
    case test

    /// This context is the default when a ``test`` context is not detected.
    case runtime
}
