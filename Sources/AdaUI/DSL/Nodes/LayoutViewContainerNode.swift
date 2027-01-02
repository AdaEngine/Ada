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
    private struct PreparedSubviews {
        let measurements: LayoutMeasurementCache
        let elements: [LayoutSubview]
    }
    private var preparedSubviews: PreparedSubviews?
    override var nodes: [ViewNode] {
        didSet {
            // LayoutSubview holds an unowned child. Drop the whole group with
            // the old list, even if the new children have the same count.
            if preparedSubviews != nil, !oldValue.elementsEqual(nodes, by: { $0 === $1 }) {
                discardMeasurements()
                markNeedsLayout(propagateToParent: false)
            }
        }
    }
    private var subviewMeasurementStamp: UInt64 = 0
    /// Sizes measured in earlier layout passes, valid while nothing in the subtree changed since
    /// `measuredSizesStamp` (see ``ViewNode/layoutMutationStamp``).
    private var measuredSizes: [ProposedViewSize: Size] = [:]
    private var measuredSizesStamp: UInt64 = 0
    private var measuresOnlySubviews: Bool
    /// Proposals a stack is typically measured with in one layout: the parent's proposal, ideal and min/max probes.
    private static let measuredSizesLimit = 8

    private var shouldBypassLayout: Bool {
        bypassSingleChildLayout && nodes.count == 1
    }

    /// Reconciliation compares the underlying layouts. Keep one level of
    /// erasure so equivalent layouts also agree on the concrete cache type.
    private static func erasing<L: Layout>(_ layout: L) -> AnyLayout {
        var erased = layout as? AnyLayout ?? AnyLayout(layout)
        while let inner = erased.layout as? AnyLayout {
            erased = inner
        }
        return erased
    }

    init<L: Layout, Content: View>(
        layout: L,
        content: Content,
        nodes: [ViewNode],
        bypassSingleChildLayout: Bool = false
    ) {
        let erased = Self.erasing(layout)
        self.layout = erased
        self.measuresOnlySubviews = erased.measuresOnlySubviews
        self.inherentLayoutProperties = L.layoutProperties
        self.bypassSingleChildLayout = bypassSingleChildLayout
        super.init(content: content, nodes: nodes)
        super.updateLayoutProperties(inherentLayoutProperties)
    }

    init<L: Layout, Content: View>(
        layout: L,
        content: @escaping () -> Content,
        bypassSingleChildLayout: Bool = false,
        buildsImmediately: Bool = false
    ) {
        let erased = Self.erasing(layout)
        self.layout = erased
        self.measuresOnlySubviews = erased.measuresOnlySubviews
        self.inherentLayoutProperties = L.layoutProperties
        self.bypassSingleChildLayout = bypassSingleChildLayout
        super.init(content: content, buildsImmediately: buildsImmediately)
        super.updateLayoutProperties(inherentLayoutProperties)
    }

    init<L: Layout, Content: View>(
        layout: L,
        content: Content,
        bypassSingleChildLayout: Bool = false,
        buildImmediately: Bool = true,
        body: @escaping (_ViewListInputs) -> _ViewListOutputs
    ) {
        let erased = Self.erasing(layout)
        self.layout = erased
        self.measuresOnlySubviews = erased.measuresOnlySubviews
        self.inherentLayoutProperties = L.layoutProperties
        self.bypassSingleChildLayout = bypassSingleChildLayout
        super.init(content: content, buildImmediately: buildImmediately, body: body)
        super.updateLayoutProperties(inherentLayoutProperties)
    }

    private func discardMeasurements() {
        preparedSubviews = nil
        measuredSizesStamp = 0
        cacheNeedsUpdate = true
    }

    override func updateViewOwner(_ owner: ViewOwner) {
        if self.owner !== owner, preparedSubviews != nil || measuredSizesStamp != 0 {
            discardMeasurements()
            markNeedsLayout(propagateToParent: false)
        }
        super.updateViewOwner(owner)
    }

    override func updateLayoutProperties(_ props: LayoutProperties) {
        let resolvedProps = inherentLayoutProperties.stackOrientation == nil ? props : inherentLayoutProperties
        guard resolvedProps != layoutProperties else {
            return
        }

        super.updateLayoutProperties(resolvedProps)
        preparedSubviews = nil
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

        let reusesMeasurements = owner != nil && !requiresLayoutOnEveryUpdate
        let prepared = prepareSubviews(reusesMeasurements)
        defer {
            if reusesMeasurements {
                prepared.measurements.finishPlacement()
            } else {
                preparedSubviews = nil
            }
        }
        let subviews = LayoutSubviews(prepared.elements, layoutDirection: environment.layoutDirection)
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
        preparedSubviews = nil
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

        let size = measureSubviews(proposal, reusing: reusesMeasurements)
        if reusesMeasurements {
            if measuredSizesStamp <= layoutMutationStamp || measuredSizes.count >= Self.measuredSizesLimit {
                measuredSizes.removeAll(keepingCapacity: true)
            }
            measuredSizes[proposal] = size
            measuredSizesStamp = Self.nextMeasurementStamp()
        }
        return size
    }

    private func prepareSubviews(_ reusing: Bool) -> PreparedSubviews {
        // A child can invalidate its intrinsic size between two size probes,
        // without rebuilding this layout. Refresh the stack's extrema as well.
        // Unmounted nodes cannot record mutations between probes.
        if (reusing && subviewMeasurementStamp <= layoutMutationStamp) || (!reusing && owner == nil) {
            discardMeasurements()
        }
        if let preparedSubviews {
            return preparedSubviews
        }
        let measurements = LayoutMeasurementCache(retainingFor: nodes.count)
        let prepared = PreparedSubviews(
            measurements: measurements,
            elements: nodes.map { LayoutSubview(node: $0, measurementCache: measurements) }
        )
        subviewMeasurementStamp = reusing ? Self.nextMeasurementStamp() : 0
        preparedSubviews = prepared
        return prepared
    }

    private func measureSubviews(_ proposal: ProposedViewSize, reusing: Bool) -> Size {
        let prepared = prepareSubviews(reusing)
        let subviews = LayoutSubviews(prepared.elements, layoutDirection: environment.layoutDirection)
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
            preparedSubviews = nil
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
            measuresOnlySubviews = node.measuresOnlySubviews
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
        preparedSubviews = nil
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
        type(of: self) != LayoutViewContainerNode.self || !measuresOnlySubviews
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
