//
//  VStackLayout.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 23.06.2024.
//

import AdaAnimation
import Math

public struct VStackLayout: Layout {
    public typealias AnimatableData = EmptyAnimatableData

    let alignment: HorizontalAlignment
    let spacing: Float?

    public init(alignment: HorizontalAlignment = .center, spacing: Float? = nil) {
        self.alignment = alignment
        self.spacing = spacing
    }

    public typealias Cache = StackLayoutCache

    public static var layoutProperties: LayoutProperties = LayoutProperties(stackOrientation: .vertical)

    public func makeCache(subviews: Subviews) -> Cache {
        var cache = StackLayoutCache()
        self.updateCache(&cache, subviews: subviews)
        return cache
    }

    public func updateCache(_ cache: inout StackLayoutCache, subviews: Subviews) {
        cache = StackLayoutCache()

        for (index, subview) in subviews.enumerated() {
            let minSize = subview.sizeThatFits(.zero)
            let maxSize = subview.sizeThatFits(.infinity)

            cache.minSizes.append(minSize)
            cache.minSize += minSize
            cache.maxSizes.append(maxSize)
            cache.maxSize += maxSize
            if maxSize.height > minSize.height {
                let spacer = subview.node is SpacerViewNode
                cache.flexibility.append(index, spacer: spacer, expands: !spacer && isExplicitlyFlexibleHeightSubview(subview))
            }

            if index != 0 {
                let space = self.spacing ?? 8
                cache.totalSubviewSpacing += space
                cache.subviewSpacings.append(space)
            } else {
                cache.subviewSpacings.append(0)
            }
        }
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> Size {
        if proposal == .zero {
            let minWidth = cache.minSizes.reduce(Float.zero) { max($0, $1.width) }
            return Size(width: minWidth, height: cache.minSize.height + cache.totalSubviewSpacing)
        }

        let proposedWidth = finiteDimension(proposal.width)
        let idealSizes = subviews.enumerated()
            .map { index, subview in
                let measured = subview.sizeThatFits(ProposedViewSize(width: proposedWidth))
                return sanitized(size: measured, fallback: cache.minSizes[index])
            }
        let idealSize = idealSizes.reduce(Size.zero) { partialResult, subviewSize in
            Size(
                width: max(partialResult.width, subviewSize.width),
                height: partialResult.height + subviewSize.height
            )
        }
        guard let proposedHeight = finiteDimension(proposal.height), !cache.flexibility.isEmpty else {
            return Size(width: idealSize.width, height: idealSize.height + cache.totalSubviewSpacing)
        }

        let minimumContentHeight = subviews.enumerated()
            .reduce(Float.zero) { partialResult, element in
                let (index, subview) = element
                return partialResult
                    + min(
                        compressionMinHeight(index: index, subview: subview, cache: cache),
                        idealSizes[index].height
                    )
            }
        let maximumContentHeight = max(cache.maxSize.height, idealSize.height)
        let proposedContentHeight = max(proposedHeight - cache.totalSubviewSpacing, 0)
        let height = min(max(proposedContentHeight, minimumContentHeight), maximumContentHeight)

        return Size(
            width: idealSize.width,
            height: height + cache.totalSubviewSpacing
        )
    }

    public func placeSubviews(in bounds: Math.Rect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        var origin: Point = bounds.origin
        var anchor: AnchorPoint = .leading

        switch self.alignment.resolved(for: subviews.layoutDirection) {
        case .leading:
            anchor = .topLeading
            origin.x = bounds.minX
        case .trailing:
            anchor = .topTrailing
            origin.x = bounds.maxX
        case .center:
            anchor = .top
            origin.x = bounds.midX
        }
        var idealHeight: Float = 0
        let proposedWidth = finiteDimension(proposal.width)
        let idealSizes: [Size] = subviews.enumerated()
            .map { index, subview in
                let measured = subview.sizeThatFits(ProposedViewSize(width: proposedWidth))
                let sanitizedSize = sanitized(size: measured, fallback: cache.minSizes[index])
                idealHeight += sanitizedSize.height
                return sanitizedSize
            }
        let layoutHeight: Float
        if !cache.flexibility.isEmpty {
            let maximumLayoutHeight = max(cache.maxSize.height, idealHeight) + cache.totalSubviewSpacing
            layoutHeight = min(maximumLayoutHeight, bounds.height)
        } else {
            layoutHeight = min(idealHeight + cache.totalSubviewSpacing, bounds.height)
        }
        let availableSpace = layoutHeight - idealHeight - cache.totalSubviewSpacing
        let distributedFlexibleIndices = cache.flexibility.indices(for: availableSpace)

        if availableSpace < 0 || cache.flexibility.hasMixedPriorities(in: distributedFlexibleIndices, subviews: subviews) {
            let assignedHeights = stackAssignedMainAxisSizes(
                idealSizes: idealSizes.map(\.height),
                minSizes: subviews.enumerated()
                    .map { index, subview in
                        min(
                            compressionMinHeight(index: index, subview: subview, cache: cache),
                            idealSizes[index].height
                        )
                    },
                maxSizes: cache.maxSizes.map(\.height),
                layoutPriorities: subviews.map(\.layoutPriority),
                flexibleIndices: distributedFlexibleIndices,
                availableSpace: availableSpace
            )

            for (index, subview) in subviews.enumerated() {
                let assignedHeight = assignedHeights[index]

                origin.y += cache.subviewSpacings[index]

                let proposal = ProposedViewSize(width: proposedWidth ?? bounds.width, height: assignedHeight)
                subview.place(at: origin, anchor: anchor, proposal: proposal)

                let newHeight = subview.dimensions(in: proposal).height
                origin.y += newHeight
            }
        } else {
            let equalizedSpacerHeights: [Float]?
            if availableSpace > 0, cache.flexibility.growsSpacers {
                equalizedSpacerHeights = equalizedSpacerMainAxisSizes(
                    idealSizes: idealSizes.map(\.height),
                    maxSizes: cache.maxSizes.map(\.height),
                    spacerIndices: distributedFlexibleIndices,
                    availableSpace: availableSpace
                )
            } else {
                equalizedSpacerHeights = nil
            }
            // Both sequences are in source order. Consume each flexible index once.
            var remaining = distributedFlexibleIndices[...]
            var availableSpace = max(availableSpace, 0)

            for (index, subview) in subviews.enumerated() {
                var idealHeight = equalizedSpacerHeights?[index] ?? idealSizes[index].height
                let isFlexible = isFlexibleSubview(index: index, cache: cache)

                if equalizedSpacerHeights == nil && remaining.first == index {
                    let slot = max(availableSpace, 0) / Float(remaining.count)
                    idealHeight += slot
                    availableSpace -= slot
                    remaining.removeFirst()
                }

                origin.y += cache.subviewSpacings[index]

                let proposal = ProposedViewSize(width: proposedWidth ?? bounds.width, height: idealHeight)
                subview.place(at: origin, anchor: anchor, proposal: proposal)

                let newHeight = subview.dimensions(in: proposal).height

                if isFlexible {
                    availableSpace -= newHeight - idealHeight
                }

                origin.y += newHeight
            }
        }
    }

    @inline(__always)
    private func finiteDimension(_ value: Float?) -> Float? {
        guard let value, value.isFinite else {
            return nil
        }

        return value
    }

    @inline(__always)
    private func sanitized(size: Size, fallback: Size) -> Size {
        Size(
            width: size.width.isFinite ? size.width : fallback.width,
            height: size.height.isFinite ? size.height : fallback.height
        )
    }

    @inline(__always)
    private func isFlexibleSubview(
        index: Int,
        cache: Cache
    ) -> Bool {
        let maxHeight = cache.maxSizes[index].height
        let minHeight = cache.minSizes[index].height
        return maxHeight > minHeight
    }

    private func compressionMinHeight(
        index: Int,
        subview: LayoutSubview,
        cache: Cache
    ) -> Float {
        guard
            let frameNode = subview.node as? FrameViewNode,
            case let .constraints(_, _, _, minHeight, _, maxHeight, _) = frameNode.frameRule,
            let maxHeight,
            !maxHeight.isFinite
        else {
            return cache.minSizes[index].height
        }

        return minHeight ?? 0
    }

    private func isExplicitlyFlexibleHeightSubview(_ subview: LayoutSubview) -> Bool {
        isExplicitlyFlexibleHeightNode(subview.node)
    }

    private func isExplicitlyFlexibleHeightNode(_ node: ViewNode) -> Bool {
        if let frameNode = node as? FrameViewNode,
            case let .constraints(_, _, _, _, _, maxHeight, _) = frameNode.frameRule,
            let maxHeight {
            return !maxHeight.isFinite
        }

        if let modifierNode = node as? ViewModifierNode {
            return isExplicitlyFlexibleHeightNode(modifierNode.contentNode)
        }

        return false
    }
}

extension VStackLayout: SubviewMeasuredLayout {
    func hasSameValues(as other: any Layout) -> Bool {
        guard let other = other as? Self else {
            return false
        }
        return other.alignment == alignment && other.spacing == spacing
    }
}
