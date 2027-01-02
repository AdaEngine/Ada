//
//  LazyVStack.swift
//  AdaEngine
//
//  Created by OpenAI on 27.04.2026.
//

import AdaInput
import AdaUtils
import Math
import OrderedCollections

/// A vertical stack that builds only rows near the visible scroll viewport.
@MainActor @preconcurrency
public struct LazyVStack<Data: RandomAccessCollection, ID: Hashable, Row: View>: View, ViewNodeBuilder {
    public typealias Body = Never
    public var body: Never { fatalError("Unreachable code") }

    let items: [Data.Element]
    let idProvider: (Data.Element) -> AnyHashable
    let alignment: HorizontalAlignment
    let spacing: Float?
    let estimatedRowHeight: Float
    let rowHeight: ((Data.Element) -> Float)?
    let overscan: Int
    let reuseRowsWithStableIDs: Bool
    let row: (Data.Element) -> Row
    private(set) var offscreenRowLimit = 0
    private(set) var rowContext: AnyHashable?
    private(set) var rowsAreEqual: ((Data.Element, Data.Element) -> Bool)?

    /// Creates a lazy vertical stack.
    /// - Parameter reuseRowsWithStableIDs: Set this to `true` only when an item's ID changes whenever its rendered row content changes.
    ///   Matching visible rows are then retained across parent updates; environment changes still rebuild them.
    /// - Parameter rowHeight: Known row heights, including offscreen rows. Supply this when heights are controlled by the data rather than measured content.
    public init(
        _ data: Data,
        id: KeyPath<Data.Element, ID>,
        alignment: HorizontalAlignment = .center,
        spacing: Float? = nil,
        estimatedRowHeight: Float = 72,
        rowHeight: ((Data.Element) -> Float)? = nil,
        overscan: Int = 8,
        reuseRowsWithStableIDs: Bool = false,
        @ViewBuilder row: @escaping (Data.Element) -> Row
    ) {
        self.items = Array(data)
        self.idProvider = { AnyHashable($0[keyPath: id]) }
        self.alignment = alignment
        self.spacing = spacing
        self.estimatedRowHeight = max(1, estimatedRowHeight)
        self.rowHeight = rowHeight
        self.overscan = max(0, overscan)
        self.reuseRowsWithStableIDs = reuseRowsWithStableIDs
        self.row = row
    }

    func buildViewNode(in context: BuildContext) -> ViewNode {
        let node = LazyVStackNode(content: self)
        node.updateEnvironment(context.environment)
        return node
    }

    /// Retains up to `limit` recently scrolled-off rows for reuse by the same item ID.
    /// A content update discards these detached rows so their inputs and actions stay current.
    @_spi(AdaEngine)
    public func retainingOffscreenRows(upTo limit: Int) -> Self {
        var stack = self
        stack.offscreenRowLimit = max(0, limit)
        return stack
    }
}

extension LazyVStack where Data.Element: Equatable {
    /// Keeps a visible row across parent updates while its element equals the element it was built from.
    ///
    /// Use this when a row's appearance depends only on its element and the environment. Reused rows keep
    /// the closures they were built with, so their actions must read changing inputs from shared state.
    /// Use `context` for shared inputs such as a view model identity or a row size preference.
    /// A change to this value or the environment refreshes every visible row.
    @_spi(AdaEngine)
    public func reusingUnchangedRows(while context: AnyHashable? = nil) -> Self {
        var stack = self
        stack.rowContext = context
        stack.rowsAreEqual = { $0 == $1 }
        return stack
    }
}

extension LazyVStack where ID == Data.Element.ID, Data.Element: Identifiable {
    /// Creates a lazy vertical stack of identifiable elements.
    /// - Parameter reuseRowsWithStableIDs: Set this to `true` only when an item's ID changes whenever its rendered row content changes.
    ///   Matching visible rows are then retained across parent updates; environment changes still rebuild them.
    /// - Parameter rowHeight: Known row heights, including offscreen rows. Supply this when heights are controlled by the data rather than measured content.
    public init(
        _ data: Data,
        alignment: HorizontalAlignment = .center,
        spacing: Float? = nil,
        estimatedRowHeight: Float = 72,
        rowHeight: ((Data.Element) -> Float)? = nil,
        overscan: Int = 8,
        reuseRowsWithStableIDs: Bool = false,
        @ViewBuilder row: @escaping (Data.Element) -> Row
    ) {
        self.init(
            data,
            id: \.id,
            alignment: alignment,
            spacing: spacing,
            estimatedRowHeight: estimatedRowHeight,
            rowHeight: rowHeight,
            overscan: overscan,
            reuseRowsWithStableIDs: reuseRowsWithStableIDs,
            row: row
        )
    }
}

@MainActor
protocol LazyScrollTargetResolving: AnyObject {
    func estimatedFrameForScrollTarget(id: AnyHashable) -> Rect?
    func refreshVisibleContent()
}

@MainActor
final class LazyVStackNode<Data: RandomAccessCollection, ID: Hashable, Row: View>: ViewContainerNode, LazyScrollTargetResolving {
    typealias Content = LazyVStack<Data, ID, Row>

    private var items: [Data.Element]
    private var alignment: HorizontalAlignment
    private var spacing: Float?
    private var estimatedRowHeight: Float
    private var overscan: Int
    private var reuseRowsWithStableIDs: Bool
    private var row: (Data.Element) -> Row
    private var rowsAreEqual: ((Data.Element, Data.Element) -> Bool)?
    private var offscreenRowLimit: Int
    private var rowContext: AnyHashable?
    private var offscreenRows: OrderedDictionary<AnyHashable, ViewNode> = [:]
    private var itemIDs: [AnyHashable]
    private var measuredHeights: [AnyHashable: Float] = [:]
    private var providedHeights: [Float]
    private var itemIndices: [AnyHashable: Int] = [:]
    // Starts for the prefix reached by placement or scrolling, including the next row.
    // Accumulate in Double so fractional heights stay aligned with the content
    // extent over thousands of rows. Round only when publishing a frame.
    private var rowOffsets: [Double] = [0]
    private var totalRowHeight: Double?
    private var measuredIntrinsicWidth: Float?

    private var rowSpacing: Float {
        spacing ?? 8
    }

    init(content: Content) {
        self.items = content.items
        self.alignment = content.alignment
        self.spacing = content.spacing
        self.estimatedRowHeight = content.estimatedRowHeight
        self.overscan = content.overscan
        self.reuseRowsWithStableIDs = content.reuseRowsWithStableIDs
        self.row = content.row
        self.rowsAreEqual = content.rowsAreEqual
        self.offscreenRowLimit = content.offscreenRowLimit
        self.rowContext = content.rowContext
        self.itemIDs = content.items.map(content.idProvider)
        self.itemIndices = Dictionary(
            itemIDs.enumerated().lazy.map { ($0.element, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        self.providedHeights = Self.providedHeights(for: content, ids: itemIDs, uniqueCount: itemIndices.count)
        super.init(content: content, nodes: [])
    }

    override func update(from newNode: ViewNode) {
        guard let other = newNode as? LazyVStackNode<Data, ID, Row> else {
            super.update(from: newNode)
            return
        }

        let previousEnvironmentVersion = environment.version
        let previouslyReusedRowsWithStableIDs = reuseRowsWithStableIDs
        let previousItems = items
        let previousIndices = itemIndices
        let previouslyComparedRows = rowsAreEqual != nil
        let previousAlignment = alignment
        let previousSpacing = spacing
        let canKeepPlacement = rowContext == other.rowContext && rowsAreEqual != nil && other.rowsAreEqual != nil
            && !reuseRowsWithStableIDs && !other.reuseRowsWithStableIDs
            && alignment == other.alignment && spacing == other.spacing
            && overscan == other.overscan && estimatedRowHeight == other.estimatedRowHeight
            && !providedHeights.isEmpty && itemIndices.count == itemIDs.count
            && itemIDs == other.itemIDs && providedHeights == other.providedHeights

        offscreenRows.removeAll(keepingCapacity: true)
        self.offscreenRowLimit = other.offscreenRowLimit
        let contextChanged = rowContext != other.rowContext
        rowContext = other.rowContext
        self.environmentTransform = other.environmentTransform
        self.setContent(other.content, marksLayout: false)
        self.items = other.items
        self.itemIDs = other.itemIDs
        self.itemIndices = other.itemIndices
        if !canKeepPlacement {
            rowOffsets = [0]
            totalRowHeight = nil
        }
        self.providedHeights = other.providedHeights
        self.alignment = other.alignment
        self.spacing = other.spacing
        self.estimatedRowHeight = other.estimatedRowHeight
        self.overscan = other.overscan
        self.reuseRowsWithStableIDs = other.reuseRowsWithStableIDs
        self.row = other.row
        self.rowsAreEqual = other.rowsAreEqual
        self.updateEnvironment(other.environment)

        let environmentChanged = environment.version != previousEnvironmentVersion
        if canKeepPlacement, !environmentChanged, let rowsAreEqual, owner != nil,
           !needsLayoutPass, environment.animationController == nil {
            let range = visibleRange()
            if nodes.count == range.count, zip(range, nodes).allSatisfy({ index, node in
                (node as? IDViewNodeModifier)?.hasCurrentRowMeasurement == true
                    && node.parent === self && node.owner === owner
                    && node.layoutProperties == layoutProperties && nodeIdentity(node) == itemIDs[index]
                    && rowsAreEqual(previousItems[index], items[index])
            }) {
                return
            }
        }
        markNeedsLayout()
        if !measuredHeights.isEmpty {
            measuredHeights = measuredHeights.filter { itemIndices[$0.key] != nil }
        }
        let reusePolicyChanged = contextChanged || reuseRowsWithStableIDs != previouslyReusedRowsWithStableIDs
            || (rowsAreEqual != nil) != previouslyComparedRows
        let updatesExistingRows = !reuseRowsWithStableIDs || environmentChanged || reusePolicyChanged
        var keepsRow: ((AnyHashable, Int) -> Bool)?
        // Rows are built with the stack's layout inputs, so a layout change must reach every row.
        let rowLayoutChanged = alignment != previousAlignment || spacing != previousSpacing
        if updatesExistingRows, !environmentChanged, !reusePolicyChanged, !rowLayoutChanged, let rowsAreEqual {
            keepsRow = { [items] id, index in
                guard let previousIndex = previousIndices[id], previousItems.indices.contains(previousIndex) else {
                    return false
                }
                return rowsAreEqual(previousItems[previousIndex], items[index])
            }
        }
        rebuildVisibleRows(in: visibleRange(), updateExistingRows: updatesExistingRows, keepsRow: keepsRow)
    }

    override func updateViewOwner(_ owner: ViewOwner) {
        if self.owner !== owner {
            for case let row as IDViewNodeModifier in nodes {
                row.discardRowMeasurement()
            }
            offscreenRows.removeAll(keepingCapacity: true)
        }
        super.updateViewOwner(owner)
        for node in nodes {
            node.updateViewOwner(owner)
        }
    }

    override func updateEnvironment(_ environment: EnvironmentValues) {
        let previousEnvironment = self.environment
        super.updateEnvironment(environment)
        if self.environment.version != previousEnvironment.version,
            Self.environmentChangeAffectsLayout(self.environment, from: previousEnvironment) {
            offscreenRows.removeAll(keepingCapacity: true)
        }
    }

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        let width: Float
        if let proposedWidth = proposal.width, proposedWidth.isFinite {
            width = proposedWidth
        } else if proposal.width == nil, nearestScrollView()?.axis.contains(.horizontal) == true {
            // Horizontal scrolling needs the ideal row width before placement.
            if nodes.isEmpty && !items.isEmpty {
                rebuildVisibleRows(in: visibleRange(), updateExistingRows: false, isViewportUpdate: true)
            }
            width = intrinsicRowWidth()
            measuredIntrinsicWidth = width
        } else {
            width = nodes.reduce(0) { max($0, $1.frame.width) }
        }

        return Size(width: width, height: totalEstimatedHeight())
    }

    override func performLayout() {
        let range = visibleRange()
        if itemIndices.count != itemIDs.count || nodes.count != range.count
            || !zip(range, nodes).allSatisfy({ itemIDs[$0.0] == nodeIdentity($0.1) }) {
            rebuildVisibleRows(in: range, updateExistingRows: false, isViewportUpdate: true)
        }

        let width = frame.width
        let xOrigin: Float
        let anchor: AnchorPoint
        switch alignment.resolved(for: environment.layoutDirection) {
        case .leading:
            xOrigin = 0
            anchor = .topLeading
        case .trailing:
            xOrigin = width
            anchor = .topTrailing
        case .center:
            xOrigin = width * 0.5
            anchor = .top
        }

        var didMeasureNewHeight = false
        var previousIndex = -2
        var nextOffset: Double = 0
        let canReuseSize = rowsAreEqual != nil && !reuseRowsWithStableIDs && !providedHeights.isEmpty
            && owner != nil && itemIndices.count == itemIDs.count
            && environment.animationController == nil && !isInsideAnimatedLayoutPass()
        for node in nodes {
            guard
                let id = nodeIdentity(node),
                let index = indexForID(id)
            else {
                continue
            }

            let measuredHeight: Float
            if !providedHeights.isEmpty {
                measuredHeight = providedHeights[index]
            } else {
                let proposal = ProposedViewSize(width: width, height: nil)
                let measuredSize = node.sizeThatFits(proposal)
                measuredHeight = max(0, measuredSize.height.isFinite ? measuredSize.height : estimatedRowHeight)
                let previous = measuredHeights[id]
                if previous != measuredHeight {
                    measuredHeights[id] = measuredHeight
                    let oldHeight = previous ?? estimatedRowHeight
                    if measuredHeight != oldHeight {
                        didMeasureNewHeight = true
                        adjustOffsets(after: index, from: oldHeight, to: measuredHeight)
                    }
                }
            }

            // Mounted rows are contiguous in the common case. Advance using the
            // just-measured height so following rows move in the same layout pass.
            let y = index == previousIndex + 1 ? nextOffset : yOffset(for: index)
            previousIndex = index
            nextOffset = y + Double(measuredHeight) + Double(rowSpacing)
            let origin = Point(x: xOrigin, y: Float(y))
            let proposal = ProposedViewSize(width: width, height: measuredHeight)
            if canReuseSize, let row = node as? IDViewNodeModifier {
                row.placeKnownRow(in: origin, anchor: anchor, proposal: proposal)
            } else {
                (node as? IDViewNodeModifier)?.discardRowMeasurement()
                node.place(in: origin, anchor: anchor, proposal: proposal)
            }
        }

        var didMeasureNewWidth = false
        if let measuredIntrinsicWidth {
            let width = intrinsicRowWidth()
            didMeasureNewWidth = width != measuredIntrinsicWidth
            self.measuredIntrinsicWidth = width
        }
        if didMeasureNewHeight || didMeasureNewWidth {
            markNeedsLayout()
            owner?.containerView?.setNeedsLayout()
        }

        invalidateLayerIfNeeded()
    }

    private func intrinsicRowWidth() -> Float {
        nodes.lazy.map { $0.sizeThatFits(.unspecified).width }.filter(\.isFinite).max() ?? 0
    }

    override func findNodeById(_ id: AnyHashable) -> ViewNode? {
        for node in nodes {
            if let found = node.findNodeById(id) {
                return found
            }
        }

        return nil
    }

    override func findNodyByAccessibilityIdentifier(_ identifier: String) -> ViewNode? {
        if let node = super.findNodyByAccessibilityIdentifier(identifier) {
            return node
        }

        for node in nodes {
            if let found = node.findNodyByAccessibilityIdentifier(identifier) {
                return found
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
        super.updateLayoutProperties(props)
        for node in nodes {
            node.updateLayoutProperties(props)
        }
    }

    override func update(_ deltaTime: AdaUtils.TimeInterval) {
        for node in nodes where node.updatingSubtreeCount > 0 {
            UILayoutDebugCounters.recordUpdateVisits(1)
            node.update(deltaTime)
        }
    }

    override func hitTest(_ point: Point, with event: any InputEvent) -> ViewNode? {
        for node in nodes.reversed() {
            let newPoint = node.convert(point, from: self)
            if let node = node.hitTest(newPoint, with: event) {
                return node
            }
        }

        return super.hitTest(point, with: event)
    }

    override func draw(with context: UIGraphicsContext) {
        var context = context
        context.environment = environment
        context.translateBy(x: self.frame.origin.x, y: -self.frame.origin.y)
        for node in nodes {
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

    func estimatedFrameForScrollTarget(id: AnyHashable) -> Rect? {
        guard let index = indexForID(id) else {
            return nil
        }

        return Rect(
            x: 0,
            y: Float(yOffset(for: index)),
            width: frame.width,
            height: height(at: index)
        )
    }

    func refreshVisibleContent() {
        performLayout()
    }

    private func rebuildVisibleRows(
        in range: Range<Int>,
        updateExistingRows: Bool,
        isViewportUpdate: Bool = false,
        keepsRow: ((AnyHashable, Int) -> Bool)? = nil
    ) {
        let oldNodes = nodes
        let canCacheRows = isViewportUpdate && offscreenRowLimit > 0 && itemIndices.count == itemIDs.count
        var oldNodesByID: [AnyHashable: ViewNode] = [:]
        oldNodesByID.reserveCapacity(oldNodes.count)
        for node in oldNodes {
            if let id = nodeIdentity(node) {
                oldNodesByID[id] = node
            }
        }

        var newNodes: [ViewNode] = []
        newNodes.reserveCapacity(max(0, range.upperBound - range.lowerBound))

        for index in range {
            let id = itemIDs[index]
            let oldNode = oldNodesByID.removeValue(forKey: id)
            if isViewportUpdate, let oldNode {
                newNodes.append(oldNode)
                continue
            }
            let resolvedNode: ViewNode

            if let oldNode, updateExistingRows, keepsRow?(id, index) != true {
                let newNode = makeRowNode(at: index, id: id)
                if newNode.canUpdate(oldNode) {
                    oldNode.update(from: newNode)
                    resolvedNode = oldNode
                } else {
                    detachRow(oldNode)
                    resolvedNode = newNode
                }
            } else {
                resolvedNode = oldNode ?? offscreenRows.removeValue(forKey: id) ?? makeRowNode(at: index, id: id)
            }

            resolvedNode.parent = self
            resolvedNode.updateLayoutProperties(layoutProperties)
            resolvedNode.updateEnvironment(environment)
            if let owner, resolvedNode.owner !== owner {
                resolvedNode.updateViewOwner(owner)
            }
            newNodes.append(resolvedNode)
        }

        for oldNode in oldNodes {
            guard let id = nodeIdentity(oldNode), oldNodesByID[id] === oldNode else {
                continue
            }
            let canReuseRow = detachRow(oldNode)
            if canCacheRows, canReuseRow {
                offscreenRows[id] = oldNode
            }
        }

        if offscreenRows.count > offscreenRowLimit {
            offscreenRows.removeFirst(offscreenRows.count - offscreenRowLimit)
        }

        nodes = newNodes
    }

    @discardableResult
    private func detachRow(_ node: ViewNode) -> Bool {
        (node as? IDViewNodeModifier)?.discardRowMeasurement()
        let hadActiveInput = offscreenRowLimit > 0 && owner?.deactivateInput(in: node) == true
        node.parent = nil
        return !hadActiveInput
    }

    private func makeRowNode(at index: Int, id: AnyHashable) -> ViewNode {
        let rowView = row(items[index])
        let identifiedRow = IDView(id: id, content: rowView)
        var inputs = _ViewInputs(parentNode: self, environment: environment)
        inputs.layout = VStackLayout(alignment: alignment, spacing: spacing)
        return IDView<Row>._makeView(_ViewGraphNode(value: identifiedRow), inputs: inputs).node
    }

    private func visibleRange() -> Range<Int> {
        guard !items.isEmpty else {
            return 0..<0
        }

        let viewport = viewportRect()
        let overscanExtent = Float(overscan) * (estimatedRowHeight + rowSpacing)
        let minY = max(0, viewport.minY - overscanExtent)
        let maxY = viewport.maxY + overscanExtent
        if rowSpacing >= 0, maxY < 0 {
            return 0..<0
        }

        // Only externally specified heights can be skipped entirely. Measured
        // content may need a layout pass in order to grow from zero.
        if !providedHeights.isEmpty, rowSpacing == 0, totalEstimatedHeight() == 0 {
            return 0..<0
        }

        // Overlapping rows can have nonmonotonic ends. Use a linear scan there.
        if rowSpacing >= 0, rowSpacing.isFinite, maxY.isFinite {
            extendOffsets(to: items.count, through: maxY)
            let start = firstRowIndex { index in
                Float(rowOffsets[index]) + height(at: index) >= minY
            }
            let end = firstRowIndex { Float(rowOffsets[$0]) > maxY }
            // A whole viewport can fit in the gap between two rows.
            return start..<max(start, end)
        }

        var firstVisibleIndex = 0
        var lastVisibleIndex = items.count - 1
        var y: Double = 0
        var foundStart = false

        for index in items.indices {
            let height = height(at: index)
            let rowMinY = Float(y)
            let rowMaxY = rowMinY + height

            if !foundStart, rowMaxY >= minY {
                firstVisibleIndex = index
                foundStart = true
            }

            if foundStart, rowMinY > maxY {
                lastVisibleIndex = max(firstVisibleIndex, index - 1)
                break
            }

            if index == items.count - 1 {
                lastVisibleIndex = index
            }

            y += Double(height) + Double(rowSpacing)
        }

        return foundStart ? firstVisibleIndex..<(lastVisibleIndex + 1) : 0..<0
    }

    private func viewportRect() -> Rect {
        guard let scrollView = nearestScrollView() else {
            return Rect(origin: .zero, size: frame.size)
        }

        var origin = frame.origin
        var ancestor = parent
        while let node = ancestor, node !== scrollView {
            origin += node.frame.origin
            ancestor = node.parent
        }
        return Rect(
            x: scrollView.contentOffset.x - origin.x,
            y: scrollView.contentOffset.y - origin.y,
            width: scrollView.frame.width,
            height: scrollView.frame.height
        )
    }

    private func nearestScrollView() -> ScrollViewNode? {
        var current = parent
        while let node = current {
            if let scrollView = node as? ScrollViewNode {
                return scrollView
            }
            current = node.parent
        }
        return nil
    }

    private func totalEstimatedHeight() -> Float {
        guard !items.isEmpty else {
            return 0
        }

        let sum: Double
        if let totalRowHeight {
            sum = totalRowHeight
        } else if providedHeights.isEmpty, measuredHeights.isEmpty {
            sum = Double(estimatedRowHeight) * Double(itemIDs.count)
            totalRowHeight = sum
        } else {
            sum = itemIDs.indices.reduce(0.0) { $0 + Double(height(at: $1)) }
            totalRowHeight = sum
        }
        return Float(sum + Double(items.count - 1) * Double(rowSpacing))
    }

    private func adjustOffsets(after index: Int, from previous: Float, to current: Float) {
        guard itemIndices.count == itemIDs.count else {
            // With duplicate IDs a measurement can also affect an earlier row.
            totalRowHeight = nil
            rowOffsets = [0]
            return
        }
        if let totalRowHeight {
            self.totalRowHeight = totalRowHeight + (Double(current) - Double(previous))
        }
        if rowOffsets.count > index + 1 {
            rowOffsets.removeLast(rowOffsets.count - index - 1)
        }
    }

    private func yOffset(for targetIndex: Int) -> Double {
        extendOffsets(to: targetIndex)
        return rowOffsets[targetIndex]
    }

    private func extendOffsets(to end: Int, through limit: Float? = nil) {
        var index = rowOffsets.count - 1
        var y = rowOffsets[index]
        while index < end {
            if let limit, Float(y) > limit {
                break
            }
            y += Double(height(at: index)) + Double(rowSpacing)
            rowOffsets.append(y)
            index += 1
        }
    }

    private func firstRowIndex(where predicate: (Int) -> Bool) -> Int {
        var lower = 0
        var upper = rowOffsets.count - 1
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if predicate(middle) {
                upper = middle
            } else {
                lower = middle + 1
            }
        }
        return lower
    }

    private func height(at index: Int) -> Float {
        if !providedHeights.isEmpty {
            return providedHeights[index]
        }
        return measuredHeights[itemIDs[index]] ?? estimatedRowHeight
    }

    private static func providedHeights(for content: Content, ids: [AnyHashable], uniqueCount: Int) -> [Float] {
        guard let rowHeight = content.rowHeight else {
            return []
        }
        let heights = content.items.map { item in
            let height = rowHeight(item)
            return height.isFinite ? max(0, height) : content.estimatedRowHeight
        }
        guard uniqueCount != ids.count else {
            return heights
        }
        // Keep the existing behavior for repeated IDs. The first index identifies
        // the row, while its last provided height applies to every occurrence.
        let latest = Dictionary(zip(ids, heights), uniquingKeysWith: { _, last in last })
        return zip(ids, heights).map { latest[$0] ?? $1 }
    }

    private func indexForID(_ id: AnyHashable) -> Int? {
        itemIndices[id]
    }

    private func nodeIdentity(_ node: ViewNode) -> AnyHashable? {
        (node as? IDViewNodeModifier)?.identifier
    }
}
