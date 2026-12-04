//
//  AnyLayout.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 23.06.2024.
//

import AdaAnimation
import Math

public struct AnyLayout: Layout {
    public typealias Cache = AnyCache
    public typealias AnimatableData = EmptyAnimatableData

    let layout: any Layout

    public struct AnyCache {
        @usableFromInline
        var value: Any
    }

    public init(erased layout: any Layout) {
        self.layout = layout
    }

    public init<L: Layout>(_ layout: L) {
        self.layout = layout
    }

    public func makeCache(subviews: Subviews) -> Cache {
        return Cache(value: self.layout.makeCache(subviews: subviews))
    }

    public func updateCache(_ cache: inout Cache, subviews: Subviews) {
        layout._updateCache(&cache, subviews: subviews)
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> Size {
        return layout._sizeThatFits(proposal, subviews: subviews, cache: &cache)
    }

    public func placeSubviews(in bounds: Math.Rect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        layout._placeSubviews(in: bounds, proposal: proposal, subviews: subviews, cache: &cache)
    }

    /// The innermost layout; containers built from inherited inputs wrap an already erased layout again.
    private var unwrappedLayout: any Layout {
        (layout as? Self)?.unwrappedLayout ?? layout
    }

    /// Whether the wrapped layout is an engine layout that measures only its subviews and its own stored values.
    /// A custom layout may read other state, so it is never assumed stable.
    var measuresOnlySubviews: Bool {
        unwrappedLayout is any SubviewMeasuredLayout
    }

    /// Whether `other` is the same engine layout with the same values. Custom layouts never match.
    func hasSameValues(as other: Self) -> Bool {
        guard let layout = unwrappedLayout as? any SubviewMeasuredLayout else {
            return false
        }
        return layout.hasSameValues(as: other.unwrappedLayout)
    }
}

/// An engine layout whose measurement and placement depend only on its subviews and its stored values,
/// so a container that keeps a layout with the same values and unchanged subviews can reuse its earlier measurements.
///
/// The comparison is internal so the public layouts do not gain a public `Equatable` conformance.
protocol SubviewMeasuredLayout: Layout {
    /// Whether `other` is the same layout type with the same stored values.
    func hasSameValues(as other: any Layout) -> Bool
}

// MARK: - AnyLayout

extension Layout {
    @inlinable
    func _sizeThatFits(_ proposal: ProposedViewSize, subviews: Subviews, cache: inout AnyLayout.Cache) -> Size {
        var layoutCache = cache.value as! Self.Cache
        let result = sizeThatFits(proposal, subviews: subviews, cache: &layoutCache)
        cache.value = layoutCache
        return result
    }

    @inlinable
    func _placeSubviews(in bounds: Rect, proposal: ProposedViewSize, subviews: Subviews, cache: inout AnyLayout.Cache) {
        var layoutCache = cache.value as! Self.Cache
        placeSubviews(in: bounds, proposal: proposal, subviews: subviews, cache: &layoutCache)
        cache.value = layoutCache
    }

    @inlinable
    func _updateCache(_ cache: inout AnyLayout.Cache, subviews: Subviews) {
        var layoutCache = cache.value as! Self.Cache
        updateCache(&layoutCache, subviews: subviews)
        cache.value = layoutCache
    }
}
