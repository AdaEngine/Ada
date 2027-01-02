//
//  ViewContainerNode.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 22.06.2024.
//

import AdaApp
import AdaInput
import AdaUtils
import Foundation
import Math
import Observation

/// View node that can store children.
/// Most used for tuple, layout stacks and other containers.
///
/// When view did notify about changes, this container calls ``invalidateContent`` method to update it child and merge them if exists.
class ViewContainerNode: ViewNode {
    var nodes: [ViewNode] {
        didSet { invalidateCaptionContainment() }
    }

    /// Virtual container nodes used to move their child from this nodes to another.
    var isVirtual: Bool = false

    override var transientEnvironmentChildren: [ViewNode] {
        nodes
    }

    /// Builder method returns a new children.
    private var body: ((_ViewListInputs) -> _ViewListOutputs)?
    private(set) var contentObservationRevision: UInt64 = 0
    /// Receives the observation callback of the latest body evaluation; a live node adopting built children takes it over.
    private var contentObservationSink: ContentObservationSink?
    private var hasBuiltContent = false
    private var hasDeferredInitialContentBuild = false

    private static var observationTrackingDepth = 0
    /// Counts outermost rebuilds of already built content. Each one may follow a state change, so a value made
    /// before it can be stale; first builds of new nodes do not count.
    private static var contentRebuildGeneration: UInt64 = 0

    init<Content: View>(content: Content, nodes: [ViewNode]) {
        self.nodes = Self.flattenVirtualNodes(nodes)
        self.body = { [content] inputs in
            return Content._makeListView(_ViewGraphNode(value: content), inputs: inputs)
        }
        super.init(content: content)

        for node in self.nodes {
            node.parent = self
        }
    }

    /// Stacks that call invalidateContent immediately can observe the first
    /// value as it is created, even outside another tracked body (e.g. a lazy
    /// row). A delayed builder must still read the latest value when mounted.
    init<Content: View>(content: @escaping () -> Content, buildsImmediately: Bool = false) {
        self.nodes = []
        let shouldTrack = buildsImmediately && Self.observationTrackingDepth == 0
        let observation = shouldTrack ? ContentObservationSink() : nil
        let initialContent = observation?.tracking(content) ?? content()
        super.init(content: initialContent)
        self.contentObservationSink = observation
        // Inside a tracked outer body the parent owns the initial reads. If
        // another rebuild intervened, do not adopt the earlier value.
        let canReuse = Self.observationTrackingDepth > 0 || observation != nil
        var pendingInitialContent: Content? = canReuse ? initialContent : nil
        let creationGeneration = Self.contentRebuildGeneration
        self.body = { inputs in
            let value: Content
            if let initialContent = pendingInitialContent, Self.contentRebuildGeneration == creationGeneration {
                value = initialContent
            } else {
                value = content()
            }
            pendingInitialContent = nil
            return Content._makeListView(_ViewGraphNode(value: value), inputs: inputs)
        }
    }

    init<Content>(
        content: Content,
        buildImmediately: Bool = true,
        body: @escaping (_ViewListInputs) -> _ViewListOutputs
    ) where Content: View {
        self.nodes = []
        self.body = body
        super.init(content: content)

        if buildImmediately {
            self.invalidateContent()
        }
    }

    /// Invalidate content with specific context.
    func invalidateContent(with inputs: _ViewListInputs, propagateLayout: Bool = true) {
        guard let body = self.body else {
            return
        }

        guard !deferInitialContentBuildIfNeeded() else {
            return
        }

        if hasBuiltContent && Self.observationTrackingDepth == 0 {
            Self.contentRebuildGeneration &+= 1
        }
        let sink = hasBuiltContent ? ContentObservationSink() : (contentObservationSink ?? ContentObservationSink())
        hasBuiltContent = true
        UILayoutDebugCounters.recordContentInvalidation()
        UILayoutDebugCounters.recordRebuild()
        sink.node = self
        sink.revision = beginContentObservation()
        contentObservationSink = sink
        let stall = Self.observationTrackingDepth == 0 ? PerformanceStallProbe.begin() : nil
        defer {
            if stall != nil {
                PerformanceStallProbe.end("UI.InvalidateContent.\(UIInspectionTypeName.stallLabel(for: content))", since: stall)
            }
        }
        Self.observationTrackingDepth += 1
        let outputs = sink.tracking { body(inputs) }
        Self.observationTrackingDepth -= 1

        let outputNodes = outputs.outputs.map(\.node)
        self.reconcileChildNodes(from: outputNodes, propagateLayout: propagateLayout)
    }

    func beginContentObservation() -> UInt64 {
        contentObservationRevision &+= 1
        return contentObservationRevision
    }

    func scheduleObservedContentInvalidation(revision: UInt64, transaction: Transaction? = nil) {
        guard contentObservationRevision == revision else {
            return
        }
        ObservedContentInvalidations.shared.enqueue(self, revision: revision, transaction: transaction)
    }

    func performObservedContentInvalidation(revision: UInt64) {
        guard contentObservationRevision == revision else {
            return
        }
        withAncestorTransaction {
            if let controller = BindingAnimationTransaction.currentController {
                performWithTransientAnimationController(controller) {
                    invalidateObservedContent()
                }
                owner?.addTransientAnimationController(controller)
            } else {
                invalidateObservedContent()
            }
        }
    }

    func invalidateObservedContent() {
        invalidateContent(propagateLayout: false)
    }

    private func deferInitialContentBuildIfNeeded() -> Bool {
        guard
            !hasBuiltContent,
            !isVirtual,
            !(content is any AnyViewTuple),
            Self.observationTrackingDepth > 0
        else {
            return false
        }

        guard !hasDeferredInitialContentBuild else {
            return true
        }

        hasDeferredInitialContentBuild = true
        return true
    }

    func flushDeferredInitialContentBuildIfNeeded() {
        guard hasDeferredInitialContentBuild, !hasBuiltContent else {
            return
        }

        hasDeferredInitialContentBuild = false
        invalidateContent()
    }

    override func isEquals(_ otherNode: ViewNode) -> Bool {
        guard otherNode is ViewContainerNode else {
            return super.isEquals(otherNode)
        }

        return super.isEquals(otherNode)
    }

    override func invalidateContent() {
        self.invalidateContent(propagateLayout: true)
    }

    override func invalidateContent(propagateLayout: Bool) {
        let previousFrameSize = frame.size
        let mutationRevision = Self.currentLayoutMutationRevision
        let inputs = _ViewInputs(
            parentNode: self,
            environment: self.environment
        )
        let listInputs = _ViewListInputs(input: inputs)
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

    func completeLocalContentInvalidation(previousFrameSize: Size, mutationRevision: UInt64) {
        let requiresAncestorLayout =
            Self.currentLayoutMutationRevision != mutationRevision
            || sizeThatFits(lastLayoutProposal) != previousFrameSize
        // Reconciliation already marked this container if a child or the child list changed.
        // A rebuild that produced the same children leaves its placement valid.
        guard requiresAncestorLayout || needsLayoutPass else {
            return
        }
        self.markNeedsLayout(propagateToParent: requiresAncestorLayout)
    }

    /// Compare and update old child nodes with a new nodes.
    func reconcileChildNodes(from newNodes: [ViewNode], propagateLayout: Bool = true) {
        let allNewNodes = Self.flattenVirtualNodes(newNodes)

        let oldNodes = self.nodes
        let reconciliation =
            self.reconcileNodesById(allNewNodes)
            ?? self.reconcileNodesByStructuralPosition(oldNodes: oldNodes, newNodes: allNewNodes)
        let didChangeStructure: Bool
        if let reused = reconciliation.reusedNodeIDs {
            didChangeStructure =
                oldNodes.count != reconciliation.nodes.count
                || oldNodes.count != reused.count
                || zip(oldNodes, reconciliation.nodes).contains { old, new in old !== new }
            if didChangeStructure {
                Self.recordLayoutMutationRequiringAncestorPass()
            }
            for oldNode in oldNodes where !reused.contains(ObjectIdentifier(oldNode)) {
                oldNode.parent = nil
            }
        } else {
            didChangeStructure = false
        }

        self.nodes = reconciliation.nodes

        let currentOwner = self.owner
        for node in nodes {
            node.updateLayoutProperties(layoutProperties)

            if let currentOwner, node.owner !== currentOwner {
                node.updateViewOwner(currentOwner)
            }
        }

        if shouldNotifyAboutChanges {
            //            self._printDebugNode()
        }

        // Children rebuilt with identical values stay clean; only a changed child or a changed child list
        // makes this container place its children again.
        if didChangeStructure || nodes.contains(where: \.needsLayoutPass) {
            self.markNeedsLayout(propagateToParent: propagateLayout)
        }
    }

    /// A plain container's own layout comes from its children, which mark themselves when they change.
    /// Subclasses measure from state of their own and keep relaying out on every update unless they opt out.
    override var requiresLayoutOnEveryUpdate: Bool {
        type(of: self) != ViewContainerNode.self
    }

    /// Initial construction and updates must expose the same children to reconciliation.
    /// Nested tuples and ForEach can otherwise leave a virtual wrapper on the first
    /// build that disappears on the next update, replacing every node beneath it.
    private static func flattenVirtualNodes(_ nodes: [ViewNode]) -> [ViewNode] {
        guard nodes.contains(where: { ($0 as? ViewContainerNode)?.isVirtual == true }) else {
            return nodes
        }
        var result: [ViewNode] = []
        result.reserveCapacity(nodes.count)
        for node in nodes {
            if let container = node as? ViewContainerNode, container.isVirtual {
                result.append(contentsOf: flattenVirtualNodes(container.nodes))
            } else {
                result.append(node)
            }
        }
        return result
    }

    private struct Reconciliation {
        let nodes: [ViewNode]
        /// nil means every original node has already been updated in place.
        let reusedNodeIDs: Set<ObjectIdentifier>?
    }

    private func reconcileNodesById(_ newNodes: [ViewNode]) -> Reconciliation? {
        guard newNodes.contains(where: { nodeIdentity($0) != nil }) else {
            return nil
        }
        var oldNodesById: [AnyHashable: ViewNode] = [:]
        var oldIdCounts: [AnyHashable: Int] = [:]
        var oldNodesWithoutId: [ViewNode] = []

        for node in self.nodes {
            if let id = nodeIdentity(node) {
                oldIdCounts[id, default: 0] += 1
                if oldIdCounts[id] == 1 {
                    oldNodesById[id] = node
                } else {
                    oldNodesById[id] = nil
                }
            } else {
                oldNodesWithoutId.append(node)
            }
        }

        guard !oldNodesById.isEmpty else {
            return nil
        }

        let newNodesWithoutId = newNodes.filter { nodeIdentity($0) == nil }
        let unkeyedReconciliation = self.reconcileNodesByStructuralPosition(
            oldNodes: oldNodesWithoutId,
            newNodes: newNodesWithoutId
        )
        var unkeyedNodesByNewNodeID: [ObjectIdentifier: ViewNode] = [:]
        for (newNode, resolvedNode) in zip(newNodesWithoutId, unkeyedReconciliation.nodes) {
            unkeyedNodesByNewNodeID[ObjectIdentifier(newNode)] = resolvedNode
        }

        var reconciledNodes: [ViewNode] = []
        reconciledNodes.reserveCapacity(newNodes.count)
        var reusedNodeIDs = unkeyedReconciliation.reusedNodeIDs
            ?? Set(oldNodesWithoutId.map(ObjectIdentifier.init))

        for newNode in newNodes {
            if let id = nodeIdentity(newNode), let oldNode = oldNodesById.removeValue(forKey: id) {
                if canReuse(oldNode, with: newNode) {
                    reconciledNodes.append(reuse(oldNode, with: newNode))
                    reusedNodeIDs.insert(ObjectIdentifier(oldNode))
                } else {
                    reconciledNodes.append(prepareNewNode(newNode))
                }
                continue
            }

            if let resolvedNode = unkeyedNodesByNewNodeID[ObjectIdentifier(newNode)] {
                reconciledNodes.append(resolvedNode)
            } else {
                reconciledNodes.append(prepareNewNode(newNode))
            }
        }

        return Reconciliation(nodes: reconciledNodes, reusedNodeIDs: reusedNodeIDs)
    }

    private func reconcileNodesByStructuralPosition(
        oldNodes: [ViewNode],
        newNodes: [ViewNode]
    ) -> Reconciliation {
        // Update the matching prefix in order. A stable stack needs no
        // replacement array or membership table, even when values change.
        var prefixEnd = 0
        while prefixEnd < oldNodes.count,
            prefixEnd < newNodes.count,
            canReuse(oldNodes[prefixEnd], with: newNodes[prefixEnd]) {
            _ = reuse(oldNodes[prefixEnd], with: newNodes[prefixEnd])
            prefixEnd += 1
        }
        if prefixEnd == oldNodes.count, prefixEnd == newNodes.count {
            return Reconciliation(nodes: oldNodes, reusedNodeIDs: nil)
        }

        var resolvedNodes = [ViewNode?](repeating: nil, count: newNodes.count)
        var reusedNodeIDs = Set<ObjectIdentifier>()
        for index in 0..<prefixEnd {
            resolvedNodes[index] = oldNodes[index]
            reusedNodeIDs.insert(ObjectIdentifier(oldNodes[index]))
        }
        var oldSuffixIndex = oldNodes.count - 1
        var newSuffixIndex = newNodes.count - 1
        while oldSuffixIndex >= prefixEnd,
            newSuffixIndex >= prefixEnd,
            canReuse(oldNodes[oldSuffixIndex], with: newNodes[newSuffixIndex]) {
            let oldNode = oldNodes[oldSuffixIndex]
            resolvedNodes[newSuffixIndex] = reuse(oldNode, with: newNodes[newSuffixIndex])
            reusedNodeIDs.insert(ObjectIdentifier(oldNode))
            oldSuffixIndex -= 1
            newSuffixIndex -= 1
        }

        if prefixEnd <= newSuffixIndex {
            for index in prefixEnd...newSuffixIndex where resolvedNodes[index] == nil {
                resolvedNodes[index] = prepareNewNode(newNodes[index])
            }
        }

        let nodes = resolvedNodes.compactMap { $0 }
        precondition(nodes.count == resolvedNodes.count, "Every reconciled view node must be resolved.")
        return Reconciliation(
            nodes: nodes,
            reusedNodeIDs: reusedNodeIDs
        )
    }

    private func nodeIdentity(_ node: ViewNode) -> AnyHashable? {
        return (node as? IDViewNodeModifier)?.identifier
    }

    private func canReuse(_ oldNode: ViewNode, with newNode: ViewNode) -> Bool {
        oldNode === newNode || newNode.canUpdate(oldNode)
    }

    private func reuse(_ oldNode: ViewNode, with newNode: ViewNode) -> ViewNode {
        // Content proxies can return the mounted node during a body rebuild.
        // Retain its identity without updating it from itself or detaching it.
        guard oldNode !== newNode else {
            oldNode.parent = self
            return oldNode
        }
        // Only leaves are measured here. Measuring every reused container would
        // recursively walk its subtree at every level and turn reconciliation
        // into O(nodeCount * depth) work.
        let measuresLeaf = Self.isLayoutPropagationSuppressed && oldNode.transientEnvironmentChildren.isEmpty
        // A leaf that marks itself when its measured inputs change needs no measuring while it stays clean;
        // its placed frame is its previous size.
        let comparesPlacedFrame = measuresLeaf && !oldNode.requiresLayoutOnEveryUpdate
        let wasPlaced = !oldNode.needsLayoutPass
        let previousSize = measuresLeaf && !comparesPlacedFrame ? oldNode.sizeThatFits(oldNode.lastLayoutProposal) : nil
        oldNode.update(from: newNode)
        if let previousSize,
            previousSize != oldNode.sizeThatFits(oldNode.lastLayoutProposal) {
            Self.recordLayoutMutationRequiringAncestorPass()
        } else if comparesPlacedFrame, oldNode.needsLayoutPass,
            !wasPlaced || oldNode.frame.size != oldNode.sizeThatFits(oldNode.lastLayoutProposal) {
            Self.recordLayoutMutationRequiringAncestorPass()
        }
        oldNode.parent = self
        return oldNode
    }

    private func prepareNewNode(_ newNode: ViewNode) -> ViewNode {
        newNode.parent = self
        newNode.markInspectionRedraw()
        return newNode
    }

    override func didMove(to parent: ViewNode?) {
        super.didMove(to: parent)
        if parent == nil {
            // A retained content proxy may already belong to the replacement
            // hierarchy. Retiring this container must not detach its new owner.
            for node in nodes where node.parent === self {
                node.parent = nil
            }
        } else {
            for node in nodes {
                node.parent = self
            }
        }
    }

    /// A mounted clock or state store must evaluate its own builder even if the
    /// incoming node has already evaluated a temporary copy.
    var buildsFromMountedState: Bool { stateContainer != nil }

    /// Stateful subclasses can keep a builder tied to their mounted runtime state.
    func updateContentBuilder(from container: ViewContainerNode) {
        body = container.body
    }

    override func update(from newNode: ViewNode) {
        super.update(from: newNode)

        guard let container = newNode as? ViewContainerNode else {
            return
        }

        updateContentBuilder(from: container)
        if buildsFromMountedState || container.nodes.isEmpty {
            if Self.isLayoutPropagationSuppressed {
                self.invalidateContent(propagateLayout: false)
            } else {
                self.invalidateContent()
            }
            return
        }

        // The adopted children were built from current state by the new node's body. Its observation now reports
        // to this node, and the callback of this node's previous evaluation is stale: it would rebuild them again.
        if let sink = container.contentObservationSink {
            container.contentObservationSink = nil
            sink.node = self
            sink.revision = self.beginContentObservation()
            self.contentObservationSink = sink
        }
        self.reconcileChildNodes(from: container.nodes)
    }

    override func updateEnvironment(_ environment: EnvironmentValues) {
        let prevVersion = self.environment.version
        super.updateEnvironment(environment)
        // Only cascade to children when this node's environment actually changed.
        // super.updateEnvironment applies environmentTransform and skips storing if the
        // resulting version is unchanged — so comparing prevVersion detects no-ops cheaply.
        guard self.environment.version != prevVersion else {
            return
        }
        for node in nodes {
            // Pass self.environment (post-transform) so children inherit the correct base.
            node.updateEnvironment(self.environment)
        }
    }

    override func findNodeById(_ id: AnyHashable) -> ViewNode? {
        for node in self.nodes {
            if let foundNode = node.findNodeById(id) {
                return foundNode
            }
        }

        return nil
    }

    override func findNodyByAccessibilityIdentifier(_ identifier: String) -> ViewNode? {
        if let node = super.findNodyByAccessibilityIdentifier(identifier) {
            return node
        }

        for node in self.nodes {
            if let foundNode = node.findNodyByAccessibilityIdentifier(identifier) {
                return foundNode
            }
        }

        return nil
    }

    override func buildMenu(with builder: any UIMenuBuilder) {
        for node in nodes {
            node.buildMenu(with: builder)
        }
    }

    override func updateLayoutProperties(_ props: LayoutProperties) {
        let previousProps = layoutProperties
        super.updateLayoutProperties(props)
        guard previousProps != layoutProperties else {
            return
        }

        for node in nodes {
            node.updateLayoutProperties(props)
        }
    }

    override func performLayout() {
        let center = Point(x: frame.width * 0.5, y: frame.height * 0.5)
        let proposal = ProposedViewSize(frame.size)

        for node in nodes {
            node.place(in: center, anchor: .center, proposal: proposal)
        }
    }

    override func update(_ deltaTime: AdaUtils.TimeInterval) {
        for node in nodes where node.updatingSubtreeCount > 0 {
            UILayoutDebugCounters.recordUpdateVisits(1)
            node.update(deltaTime)
        }
    }

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        let size = proposal.replacingUnspecifiedDimensions()
        return nodes.reduce(size) { result, node in
            let size = node.sizeThatFits(proposal)
            return Size(width: max(result.width, size.width), height: max(result.height, size.height))
        }
    }

    override func hitTest(_ point: Point, with event: any InputEvent) -> ViewNode? {
        flushDeferredInitialContentBuildIfNeeded()
        for node in self.nodes.reversed() {
            let newPoint = node.convert(point, from: self)
            if let node = node.hitTest(newPoint, with: event) {
                return node
            }
        }

        return super.hitTest(point, with: event)
    }

    override func updateViewOwner(_ owner: ViewOwner) {
        super.updateViewOwner(owner)

        for node in nodes {
            node.updateViewOwner(owner)
        }
    }

    override func draw(with context: UIGraphicsContext) {
        flushDeferredInitialContentBuildIfNeeded()
        var context = context
        context.environment = environment
        context.translateBy(x: self.frame.origin.x, y: -self.frame.origin.y)
        // NOTE: Dirty-rect drawing must be paired with clipping/scissor.
        // Without clipping, drawing a large background that intersects dirtyRect can
        // overwrite the whole surface while other nodes are skipped, causing "disappearing" UI.
        for node in self.nodes {
            node.draw(with: context)
        }
    }

    override func drawInspectionChildLayoutBounds(with context: UIGraphicsContext) {
        for node in nodes {
            node.drawInspectionLayoutBounds(with: context)
        }
    }

    override func drawInspectionChildRedrawFlashes(
        with context: UIGraphicsContext,
        baselineRevision: UInt64
    ) {
        for node in nodes {
            node.drawInspectionRedrawFlashes(
                with: context,
                baselineRevision: baselineRevision
            )
        }
    }

    override func drawInspectionChildSelectionBounds(
        with context: UIGraphicsContext,
        mode: UIDebugOverlayMode,
        focusedNode: ViewNode?,
        hitTestNode: ViewNode?
    ) {
        for node in nodes {
            node.drawInspectionSelectionBounds(
                with: context,
                mode: mode,
                focusedNode: focusedNode,
                hitTestNode: hitTestNode
            )
        }
    }

    override func debugDescription(hierarchy: Int = 0, identation: Int = 2) -> String {
        let indent = String(repeating: " ", count: hierarchy * identation)
        var string = super.debugDescription(hierarchy: hierarchy)
        let newValue = self.nodes.reduce(
            into: indent,
            { partialResult, node in
                partialResult += "\n" + node.debugDescription(hierarchy: hierarchy + 1, identation: identation)
            }
        )
        string.append("\n\(indent)> nodes:")
        string.append(newValue)
        return string
    }
}

/// Delivers a body's observation callback to the node that currently shows that body's output.
@MainActor
private final class ContentObservationSink {
    weak var node: ViewContainerNode?
    var revision: UInt64 = 0

    func tracking<Value>(_ read: () -> Value) -> Value {
        withObservationTracking(read) { [self] in
            let transaction = UITransactionContext.current
            Task { @MainActor in
                node?.scheduleObservedContentInvalidation(revision: revision, transaction: transaction)
            }
        }
    }
}
