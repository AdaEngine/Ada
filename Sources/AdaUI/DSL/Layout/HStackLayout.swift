//
//  HStackLayout.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 23.06.2024.
//

import AdaAnimation
import Math

public struct StackLayoutCache {
    var flexibility = StackFlexibility()
    var minSizes: [Size] = []
    var maxSizes: [Size] = []

    var minSize: Size = .zero
    var maxSize: Size = .zero

    var totalSubviewSpacing: Float = .zero
    var subviewSpacings: [Float] = []
}

public struct HStackLayout: Layout {
    public typealias AnimatableData = EmptyAnimatableData

    let alignment: VerticalAlignment
    let spacing: Float?

    public init(alignment: VerticalAlignment = .center, spacing: Float?) {
        self.alignment = alignment
        self.spacing = spacing
    }

    public typealias Cache = StackLayoutCache

    public static var layoutProperties: LayoutProperties = LayoutProperties(stackOrientation: .horizontal)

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
            if maxSize.width > minSize.width {
                let spacer = subview.node is SpacerViewNode
                cache.flexibility.append(index, spacer: spacer, expands: !spacer && isExplicitlyFlexibleWidthSubview(subview))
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
            let minHeight = cache.minSizes.reduce(Float.zero) { max($0, $1.height) }
            return Size(width: cache.minSize.width + cache.totalSubviewSpacing, height: minHeight)
        }

        let proposedHeight = finiteDimension(proposal.height)
        let idealSizes = subviews.enumerated()
            .map { index, subview in
                let measured = subview.sizeThatFits(ProposedViewSize(height: proposedHeight))
                return sanitized(size: measured, fallback: cache.minSizes[index])
            }
        let idealSize = idealSizes.reduce(Size.zero) { partialResult, subviewSize in
            Size(
                width: partialResult.width + subviewSize.width,
                height: max(partialResult.height, subviewSize.height)
            )
        }
        guard let proposedWidth = finiteDimension(proposal.width), !cache.flexibility.isEmpty else {
            return Size(width: idealSize.width + cache.totalSubviewSpacing, height: idealSize.height)
        }

        let minimumContentWidth = subviews.enumerated()
            .reduce(Float.zero) { partialResult, element in
                let (index, subview) = element
                return partialResult
                    + min(
                        compressionMinWidth(index: index, subview: subview, cache: cache),
                        idealSizes[index].width
                    )
            }
        let proposedContentWidth = max(proposedWidth - cache.totalSubviewSpacing, 0)
        let width = min(max(proposedContentWidth, minimumContentWidth), cache.maxSize.width)

        return Size(
            width: width + cache.totalSubviewSpacing,
            height: idealSize.height
        )
    }

    public func placeSubviews(in bounds: Rect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        var origin: Point = bounds.origin
        var anchor: AnchorPoint = .leading
        let isRightToLeft = subviews.layoutDirection == .rightToLeft

        switch self.alignment {
        case .top:
            anchor = isRightToLeft ? .topTrailing : .topLeading
            origin.y = bounds.minY
        case .bottom:
            anchor = isRightToLeft ? .bottomTrailing : .bottomLeading
            origin.y = bounds.maxY
        case .center:
            anchor = isRightToLeft ? .trailing : .leading
            origin.y = bounds.midY
        }
        var idealWidth: Float = 0
        let proposedHeight = finiteDimension(proposal.height)
        let idealSizes: [Size] = subviews.enumerated()
            .map { index, subview in
                let size = subview.sizeThatFits(ProposedViewSize(height: proposedHeight))
                let sanitizedSize = sanitized(size: size, fallback: cache.minSizes[index])
                idealWidth += sanitizedSize.width
                return sanitizedSize
            }
        let layoutWidth: Float
        if !cache.flexibility.isEmpty {
            layoutWidth = min(cache.maxSize.width + cache.totalSubviewSpacing, bounds.width)
        } else {
            layoutWidth = min(idealWidth + cache.totalSubviewSpacing, bounds.width)
        }
        origin.x = isRightToLeft ? bounds.maxX : bounds.minX

        let availableSpace = layoutWidth - idealWidth - cache.totalSubviewSpacing
        let distributedFlexibleIndices = cache.flexibility.indices(for: availableSpace)

        if availableSpace < 0 || cache.flexibility.hasMixedPriorities(in: distributedFlexibleIndices, subviews: subviews) {
            let assignedWidths = stackAssignedMainAxisSizes(
                idealSizes: idealSizes.map(\.width),
                minSizes: subviews.enumerated()
                    .map { index, subview in
                        min(
                            compressionMinWidth(index: index, subview: subview, cache: cache),
                            idealSizes[index].width
                        )
                    },
                maxSizes: cache.maxSizes.map(\.width),
                layoutPriorities: subviews.map(\.layoutPriority),
                flexibleIndices: distributedFlexibleIndices,
                availableSpace: availableSpace
            )

            for (index, subview) in subviews.enumerated() {
                let assignedWidth = assignedWidths[index]

                origin.x += isRightToLeft ? -cache.subviewSpacings[index] : cache.subviewSpacings[index]

                let proposal = ProposedViewSize(width: assignedWidth, height: idealSizes[index].height)
                subview.place(at: origin, anchor: anchor, proposal: proposal)

                let newWidth = subview.dimensions(in: proposal).width
                origin.x += isRightToLeft ? -newWidth : newWidth
            }
        } else {
            let equalizedSpacerWidths: [Float]?
            if availableSpace > 0, cache.flexibility.growsSpacers {
                equalizedSpacerWidths = equalizedSpacerMainAxisSizes(
                    idealSizes: idealSizes.map(\.width),
                    maxSizes: cache.maxSizes.map(\.width),
                    spacerIndices: distributedFlexibleIndices,
                    availableSpace: availableSpace
                )
            } else {
                equalizedSpacerWidths = nil
            }
            // Both sequences are in source order. Consume each flexible index once.
            var remaining = distributedFlexibleIndices[...]
            var availableSpace = max(availableSpace, 0)

            for (index, subview) in subviews.enumerated() {
                var idealWidth = equalizedSpacerWidths?[index] ?? idealSizes[index].width
                let isFlexible = isFlexibleSubview(index: index, cache: cache)

                if equalizedSpacerWidths == nil && remaining.first == index {
                    let slot = max(availableSpace, 0) / Float(remaining.count)
                    idealWidth += slot
                    availableSpace -= slot
                    remaining.removeFirst()
                }

                origin.x += isRightToLeft ? -cache.subviewSpacings[index] : cache.subviewSpacings[index]

                let proposal = ProposedViewSize(width: idealWidth, height: idealSizes[index].height)
                subview.place(at: origin, anchor: anchor, proposal: proposal)

                let newWidth = subview.dimensions(in: proposal).width

                if isFlexible {
                    availableSpace -= newWidth - idealWidth
                }

                origin.x += isRightToLeft ? -newWidth : newWidth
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
        let maxWidth = cache.maxSizes[index].width
        let minWidth = cache.minSizes[index].width
        return maxWidth > minWidth
    }

    private func compressionMinWidth(
        index: Int,
        subview: LayoutSubview,
        cache: Cache
    ) -> Float {
        guard
            let frameNode = subview.node as? FrameViewNode,
            case let .constraints(minWidth, _, maxWidth, _, _, _, _) = frameNode.frameRule,
            let maxWidth,
            !maxWidth.isFinite
        else {
            return cache.minSizes[index].width
        }

        return minWidth ?? 0
    }

    private func isExplicitlyFlexibleWidthSubview(_ subview: LayoutSubview) -> Bool {
        isExplicitlyFlexibleWidthNode(subview.node)
    }

    private func isExplicitlyFlexibleWidthNode(_ node: ViewNode) -> Bool {
        if let frameNode = node as? FrameViewNode,
            case let .constraints(_, _, maxWidth, _, _, _, _) = frameNode.frameRule,
            let maxWidth {
            return !maxWidth.isFinite
        }

        if let modifierNode = node as? ViewModifierNode {
            return isExplicitlyFlexibleWidthNode(modifierNode.contentNode)
        }

        return false
    }
}

extension HStackLayout: SubviewMeasuredLayout {
    func hasSameValues(as other: any Layout) -> Bool {
        guard let other = other as? Self else {
            return false
        }
        return other.alignment == alignment && other.spacing == spacing
    }
}
