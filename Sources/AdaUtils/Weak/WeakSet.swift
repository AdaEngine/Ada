//
//  WeakSet.swift
//  AdaEngine
//
//  Created by v.prusakov on 7/3/22.
//

/// A set of weak references.
public struct WeakSet<T: AnyObject>: Sequence {
    public typealias Element = T
    public typealias Iterator = WeakIterator

    var buffer: Set<WeakBox<T>>

    /// False may include expired entries. True guarantees there is no work.
    package var isKnownEmpty: Bool { buffer.isEmpty }

    public var count: Int {
        return self.buffer.count(where: { !$0.isEmpty })
    }

    @safe
    public final class WeakIterator: IteratorProtocol {
        private var entries: Set<WeakBox<T>>.Iterator

        init(buffer: Set<WeakBox<T>>) {
            // The set iterator keeps a copy-on-write membership snapshot.
            // Check liveness at each step, including after an earlier yield.
            entries = buffer.makeIterator()
        }

        public func next() -> Element? {
            while let box = entries.next() {
                if let value = box.value {
                    return value
                }
            }
            return nil
        }
    }

    public func makeIterator() -> Iterator {
        return WeakIterator(buffer: self.buffer)
    }

    public mutating func insert(_ member: T) {
        if buffer.contains(where: { $0.isEmpty }) {
            buffer = buffer.filter { !$0.isEmpty }
        }
        buffer.insert(WeakBox(value: member))
    }

    mutating func remove(_ member: T) {
        self.buffer.remove(WeakBox(value: member))
    }
}

extension WeakSet: ExpressibleByArrayLiteral {
    public typealias ArrayLiteralElement = T

    public init(arrayLiteral elements: ArrayLiteralElement...) {
        self.buffer = elements.isEmpty ? [] : Set(elements.map { WeakBox(value: $0) })
    }
}
