//
//  LayoutViewContainerNode.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 02.07.2024.
//

import AdaUtils
import Math

/// The container that can layout it childs with specific ``Layout``.
class LayoutViewContainerNode: ViewContainerNode {
    /// Background/overlay layouts forward metadata from their content, not decoration children.
    var relativePositionContentIndex: Int?
    override var relativeLayoutPosition: Point? {
        guard let index = relativePositionContentIndex, nodes.indices.contains(index) else {
            return nil
        }
        return nodes[index].relativeLayoutPosition
    }
    private(set) var layout: AnyLayout
    private var inherentLayoutProperties: LayoutProperties
    private var bypassSingleChildLayout: Bool
    private var cache: AnyLayout.Cache?
    private var cacheNeedsUpdate = true
    private var layoutPassMeasurementCache: LayoutMeasurementCache?
    /// Sizes measured in earlier layout passes, valid while nothing in the subtree changed since
    /// `measuredSizesStamp` (see ``ViewNode/layoutMutationStamp``).
    private var measuredSizes: [ProposedViewSize: Size] = [:]
    private var measuredSizesStamp: UInt64 = 0
    /// Proposals a stack is typically measured with in one layout: the parent's proposal, ideal and min/max probes.
    private static let measuredSizesLimit = 8

    private var shouldBypassLayout: Bool {
        bypassSingleChildLayout && nodes.count == 1
    }

    init<L: Layout, Content: View>(
        layout: L,
        content: Content,
        nodes: [ViewNode],
        bypassSingleChildLayout: Bool = false
    ) {
        self.layout = AnyLayout(layout)
        self.inherentLayoutProperties = L.layoutProperties
        self.bypassSingleChildLayout = bypassSingleChildLayout
        super.init(content: content, nodes: nodes)
        super.updateLayoutProperties(inherentLayoutProperties)
    }

    init<L: Layout, Content: View>(
        layout: L,
        content: @escaping () -> Content,
        bypassSingleChildLayout: Bool = false
    ) {
        self.layout = AnyLayout(layout)
        self.inherentLayoutProperties = L.layoutProperties
        self.bypassSingleChildLayout = bypassSingleChildLayout
        super.init(content: content)
        super.updateLayoutProperties(inherentLayoutProperties)
    }

    init<L: Layout, Content: View>(
        layout: L,
        content: Content,
        bypassSingleChildLayout: Bool = false,
        buildImmediately: Bool = true,
        body: @escaping (_ViewListInputs) -> _ViewListOutputs
    ) {
        self.layout = AnyLayout(layout)
        self.inherentLayoutProperties = L.layoutProperties
        self.bypassSingleChildLayout = bypassSingleChildLayout
        super.init(content: content, buildImmediately: buildImmediately, body: body)
        super.updateLayoutProperties(inherentLayoutProperties)
    }

    override func updateLayoutProperties(_ props: LayoutProperties) {
        let resolvedProps = inherentLayoutProperties.stackOrientation == nil ? props : inherentLayoutProperties
        guard resolvedProps != layoutProperties else {
            return
        }

        super.updateLayoutProperties(resolvedProps)
        cacheNeedsUpdate = true
    }

    override func performLayout() {
        flushDeferredInitialContentBuildIfNeeded()

        if shouldBypassLayout, let node = nodes.first {
            let center = Point(x: frame.width * 0.5, y: frame.height * 0.5)
            let proposal = ProposedViewSize(frame.size)
            node.place(in: center, anchor: .center, proposal: proposal)
            self.invalidateLayerIfNeeded()
            return
        }

        performLayout(
            in: Rect(origin: .zero, size: self.frame.size),
            proposal: ProposedViewSize(width: self.frame.width, height: self.frame.height)
        )
    }

    /// Perform layout with custom bounds and proposal.
    /// Subclasses like ``ScrollViewNode`` use this to place children within
    /// the content area instead of the visible frame.
    func performLayout(in bounds: Rect, proposal: ProposedViewSize) {
        flushDeferredInitialContentBuildIfNeeded()

        let measurementCache = layoutPassMeasurementCache ?? LayoutMeasurementCache()
        defer {
            layoutPassMeasurementCache = nil
        }
        let subviews = LayoutSubviews(
            self.nodes.map { LayoutSubview(node: $0, measurementCache: measurementCache) },
            layoutDirection: environment.layoutDirection
        )
        ensureCache(for: subviews)

        guard var cache else {
            return
        }

        layout.placeSubviews(
            in: bounds,
            proposal: proposal,
            subviews: subviews,
            cache: &cache
        )

        self.cache = cache
        self.invalidateLayerIfNeeded()
    }

    override func invalidateContent() {
        self.invalidateContent(propagateLayout: true)
    }

    override func invalidateContent(propagateLayout: Bool) {
        let previousFrameSize = frame.size
        let mutationRevision = Self.currentLayoutMutationRevision
        var inputs = _ViewInputs(parentNode: self, environment: self.environment)
        inputs.layout = self.layout
        let listInputs = _ViewListInputs(input: inputs)
        layoutPassMeasurementCache = nil
        cacheNeedsUpdate = true
        if propagateLayout {
            self.invalidateContent(with: listInputs)
            self.markNeedsLayout()
            self.invalidateNearestLayer()
            owner?.containerView?.setNeedsLayout()
            return
        }

        Self.withSuppressedLayoutPropagation {
            self.invalidateContent(with: listInputs, propagateLayout: false)
        }

        self.completeLocalContentInvalidation(
            previousFrameSize: previousFrameSize,
            mutationRevision: mutationRevision
        )
        self.invalidateNearestLayer()
        owner?.containerView?.setNeedsLayout(in: visualAbsoluteFrame())
    }

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        flushDeferredInitialContentBuildIfNeeded()

        if shouldBypassLayout, let node = nodes.first {
            return node.sizeThatFits(proposal)
        }

        // Only mounted nodes record their mutations (see `layoutMutationStamp`), so only they reuse sizes.
        let reusesMeasurements = owner != nil && !requiresLayoutOnEveryUpdate
        if reusesMeasurements, measuredSizesStamp > layoutMutationStamp, let size = measuredSizes[proposal] {
            return size
        }

        let size = measureSubviews(proposal)
        if reusesMeasurements {
            if measuredSizesStamp <= layoutMutationStamp || measuredSizes.count >= Self.measuredSizesLimit {
                measuredSizes.removeAll(keepingCapacity: true)
            }
            measuredSizes[proposal] = size
            measuredSizesStamp = Self.nextMeasurementStamp()
        }
        return size
    }

    private func measureSubviews(_ proposal: ProposedViewSize) -> Size {
        let measurementCache = layoutPassMeasurementCache ?? LayoutMeasurementCache()
        layoutPassMeasurementCache = measurementCache
        let subviews = LayoutSubviews(
            self.nodes.map { LayoutSubview(node: $0, measurementCache: measurementCache) },
            layoutDirection: environment.layoutDirection
        )
        ensureCache(for: subviews)

        guard var cache else {
            return proposal.replacingUnspecifiedDimensions()
        }

        return layout.sizeThatFits(proposal, subviews: subviews, cache: &cache)
    }

    override func updateEnvironment(_ environment: EnvironmentValues) {
        let previousEnvironment = self.environment
        super.updateEnvironment(environment)
        if self.environment.version != previousEnvironment.version,
            Self.environmentChangeAffectsLayout(self.environment, from: previousEnvironment) {
            layoutPassMeasurementCache = nil
            cacheNeedsUpdate = true
            self.markNeedsLayout()
        }
    }

    override func update(from newNode: ViewNode) {
        var layoutChanged = true
        if let node = newNode as? LayoutViewContainerNode {
            let inherentPropertiesChanged = node.inherentLayoutProperties != inherentLayoutProperties
            layoutChanged =
                !node.layout.hasSameValues(as: layout)
                || inherentPropertiesChanged
                || node.bypassSingleChildLayout != bypassSingleChildLayout
                || node.relativePositionContentIndex != relativePositionContentIndex
            layout = node.layout
            inherentLayoutProperties = node.inherentLayoutProperties
            bypassSingleChildLayout = node.bypassSingleChildLayout
            relativePositionContentIndex = node.relativePositionContentIndex
            if layoutChanged {
                cache = nil
            }
            // Inherited properties come from the parent; the new node is not inserted yet and has none of them,
            // so adopting its properties when nothing inherent changed would drop and restore them every update.
            if inherentPropertiesChanged {
                updateLayoutProperties(node.layoutProperties)
            }
        }
        layoutPassMeasurementCache = nil
        cacheNeedsUpdate = true
        // An unchanged stack keeps its placement; reconciliation marks it when a child changes.
        if layoutChanged || requiresLayoutOnEveryUpdate {
            markNeedsLayout()
        }
        super.update(from: newNode)
    }

    /// Engine stacks lay out from their stored values and their children only, so an update with the same
    /// values needs no layout. Subclasses and custom layouts read other state and relayout on every update.
    override var requiresLayoutOnEveryUpdate: Bool {
        type(of: self) != LayoutViewContainerNode.self || !layout.measuresOnlySubviews
    }

    private func ensureCache(for subviews: LayoutSubviews) {
        if cache == nil {
            cache = layout.makeCache(subviews: subviews)
            cacheNeedsUpdate = false
            return
        }

        guard cacheNeedsUpdate, var cache else {
            return
        }

        layout.updateCache(&cache, subviews: subviews)
        self.cache = cache
        cacheNeedsUpdate = false
    }
}
