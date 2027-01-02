//
//  LayoutSubviews.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 23.06.2024.
//

import Math

@MainActor
final class LayoutMeasurementCache {
    private struct Key: Hashable {
        // The layout can retain its subviews across an in-pass mutation.
        let stamp: UInt64
        let nodeID: ObjectIdentifier
        let proposal: ProposedViewSize

        func replacingProposal(_ proposal: ProposedViewSize) -> Self {
            Self(stamp: stamp, nodeID: nodeID, proposal: proposal)
        }
    }

    /// Most small layouts need only a few probes. Keep the current pass
    /// and the preceding pass independent, including their overflow storage.
    private struct Probes {
        var first: (Key, Probe)?
        var second: (Key, Probe)?
        var third: (Key, Probe)?
        var overflow: [Key: Probe] = [:]

        var count: Int {
            guard first != nil else { return 0 }
            guard second != nil else { return 1 }
            return third == nil ? 2 : 3 + overflow.count
        }

        subscript(_ key: Key) -> Probe? {
            if let first, first.0 == key { return first.1 }
            if let second, second.0 == key { return second.1 }
            if let third, third.0 == key { return third.1 }
            return overflow.isEmpty ? nil : overflow[key]
        }

        mutating func insert(_ probe: Probe, for key: Key) {
            if first == nil {
                first = (key, probe)
            } else if second == nil {
                second = (key, probe)
            } else if third == nil {
                third = (key, probe)
            } else {
                overflow[key] = probe
            }
        }

        mutating func clear() {
            first = nil
            second = nil
            third = nil
            overflow.removeAll(keepingCapacity: true)
        }
    }

    private var sizes = Probes()
    private var previous = Probes()
    private let limit: Int

    private struct Probe {
        let size: Size
        let exact: Bool
    }

    init(retainingFor subviewCount: Int = 0) {
        limit = 8 * subviewCount
    }

    // Only the preceding pass can contribute exact measurements. The two
    // small tables trade places so dragging never accumulates old widths.
    func finishPlacement() {
        swap(&previous, &sizes)
        sizes.clear()
    }

    func size(for node: ViewNode, proposal: ProposedViewSize) -> Size {
        let key = Key(stamp: node.layoutMutationStamp, nodeID: node.id, proposal: proposal)
        if let probe = sizes[key] {
            return probe.size
        }

        // A parent may probe many widths without ever placing the subtree.
        if limit > 0, sizes.count >= limit { sizes.clear() }
        if let size = compatibleCachedSize(for: key) {
            sizes.insert(Probe(size: size, exact: false), for: key)
            return size
        }

        if let probe = previous[key], probe.exact {
            sizes.insert(probe, for: key)
            return probe.size
        }
        let size = node.sizeThatFits(proposal)
        sizes.insert(Probe(size: size, exact: true), for: key)
        return size
    }

    // A compatible single-axis proposal can only stand in for the fully
    // specified size in the pass that asked for that single-axis probe.
    private func compatibleCachedSize(for key: Key) -> Size? {
        if let width = key.proposal.width, let height = key.proposal.height {
            let widthOnly = key.replacingProposal(ProposedViewSize(width: width))
            if let size = sizes[widthOnly]?.size, size.height == height {
                return size
            }

            let heightOnly = key.replacingProposal(ProposedViewSize(height: height))
            if let size = sizes[heightOnly]?.size, size.width == width {
                return size
            }
        }

        return nil
    }
}

/// A layout subview.
public struct LayoutSubview: Equatable {
    /// The node.
    unowned let node: ViewNode
    private let measurementCache: LayoutMeasurementCache?

    /// The priority this subview receives when its parent layout apportions space.
    @MainActor
    public var layoutPriority: Double {
        node.layoutPriority
    }

    /// Check if two layout subviews are equal.
    ///
    /// - Parameter lhs: The left layout subview.
    /// - Parameter rhs: The right layout subview.
    /// - Returns: A Boolean value indicating whether the two layout subviews are equal.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        return lhs.node.id == rhs.node.id
    }

    init(node: ViewNode, measurementCache: LayoutMeasurementCache? = nil) {
        self.node = node
        self.measurementCache = measurementCache
    }

    /// Place the layout subview at a specific point.
    ///
    /// - Parameter point: The point to place the layout subview at.
    /// - Parameter anchor: The anchor point.
    /// - Parameter proposal: The proposed view size.
    @MainActor
    public func place(at point: Point, anchor: AnchorPoint, proposal: ProposedViewSize) {
        let size = self.sizeThatFits(proposal)
        node.place(in: point, anchor: anchor, proposal: proposal, measuredSize: size)
    }

    /// Calculate the size that fits the proposal.
    ///
    /// - Parameter proposal: The proposed view size.
    /// - Returns: The size that fits the proposal.
    @MainActor
    public func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        if let measurementCache {
            return measurementCache.size(for: node, proposal: proposal)
        }

        return self.node.sizeThatFits(proposal)
    }

    /// Calculate the dimensions of the layout subview.
    ///
    /// - Parameter proposal: The proposed view size.
    /// - Returns: The dimensions of the layout subview.
    @MainActor
    func dimensions(in _: ProposedViewSize) -> Size {
        return node.frame.size
    }
}

/// A layout subviews.
public struct LayoutSubviews: Sequence, Collection {
    /// The horizontal direction of the layout container.
    public let layoutDirection: LayoutDirection

    /// Get the next index after the given index.
    ///
    /// - Parameter i: The index.
    /// - Returns: The next index.
    public func index(after i: Int) -> Int {
        return self.data.index(after: i)
    }

    /// Get the layout subview at the given position.
    ///
    /// - Parameter position: The position.
    /// - Returns: The layout subview.
    public subscript(position: Int) -> LayoutSubview {
        _read {
            yield self.data[position]
        }
    }

    /// The element type.
    public typealias Element = LayoutSubview
    /// The iterator type.
    public typealias Iterator = IndexingIterator<[Element]>

    /// The data.
    let data: [Element]

    /// Initialize a new layout subviews.
    ///
    /// - Parameter data: The data.
    init(_ data: [Element], layoutDirection: LayoutDirection) {
        self.data = data
        self.layoutDirection = layoutDirection
    }

    public var count: Int { data.count }

    public var startIndex: Int {
        data.startIndex
    }

    public var endIndex: Int {
        data.endIndex
    }

    public func makeIterator() -> IndexingIterator<[Element]> {
        return data.makeIterator()
    }
}
