//
//  PaddingModifier.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 24.06.2024.
//

import Math

public enum Edge: UInt8, Equatable, Hashable, Sendable {
    case top
    case bottom
    case leading
    case trailing
}

extension Edge {
    public struct Set: OptionSet, Sendable {
        public let rawValue: UInt8

        public init(rawValue: UInt8) {
            self.rawValue = rawValue
        }

        public static let top = Self(rawValue: 1 << 0)
        public static let leading = Self(rawValue: 1 << 1)
        public static let bottom = Self(rawValue: 1 << 2)
        public static let trailing = Self(rawValue: 1 << 3)

        public static let all: Set = [.top, .leading, .bottom, .trailing]
        public static let horizontal: Set = [.leading, .trailing]
        public static let vertical: Set = [.top, .bottom]

        public init(_ edge: Edge) {
            switch edge {
            case .top:
                self = .top
            case .leading:
                self = .leading
            case .bottom:
                self = .bottom
            case .trailing:
                self = .trailing
            }
        }
    }
}

/// The inset distances for the sides of a rectangle.
public struct EdgeInsets: Codable, Equatable, Hashable, Sendable {
    public var top: Float
    public var leading: Float
    public var bottom: Float
    public var trailing: Float

    /// Returns new instance where all values is zero.
    public init() {
        self.top = 0
        self.leading = 0
        self.bottom = 0
        self.trailing = 0
    }

    public init(top: Float, leading: Float, bottom: Float, trailing: Float) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }

    public init(_ length: Float) {
        self.top = length
        self.leading = length
        self.bottom = length
        self.trailing = length
    }

    /// Returns new instance where all values is zero.
    static let zero = Self(0)
}

extension View {
    /// Adds an equal padding amount to specific edges of this view.
    /// - Parameter edges: The set of edges to pad for this view. The default is all.
    /// - Parameter length: An amount, given in points, to pad this view on the specified edges. The default value of this parameter is nil.
    /// - Returns: A view that’s padded by the specified amount on the specified edges.
    public func padding(_ edges: Edge.Set = .all, _ length: Float? = nil) -> some View {
        self.modifier(
            PaddingViewModifier(
                edges: edges,
                insets: length.map { EdgeInsets(top: $0, leading: $0, bottom: $0, trailing: $0) } ?? EdgeInsets(),
                content: self
            )
        )
    }

    /// Adds an equal padding amount to specific edges of this view.
    /// - Parameter insets: An ``EdgeInsets`` instance that contains padding amounts for each edge.
    /// - Returns: A view that’s padded by the specified amount on the specified edges.
    public func padding(_ insets: EdgeInsets) -> some View {
        self.modifier(PaddingViewModifier(edges: .all, insets: insets, content: self))
    }

    /// Constrain controls inside an edge-to-edge surface. Resolve the physical
    /// insets in layout so rotation and keyboard updates can reuse the content.
    @_spi(Internal)
    public func paddingForIgnoredSafeArea(_ edges: Edge.Set) -> some View {
        self.modifier(PaddingViewModifier(edges: edges, insets: nil, content: self))
    }

    /// Adds an equal padding amount to specific edges of this view.
    /// - Parameter length: The amount, given in points, to pad this view on all edges.
    /// - Returns: A view that’s padded by the specified amount on the specified edges.
    public func padding(_ length: Float) -> some View {
        self.modifier(
            PaddingViewModifier(
                edges: .all,
                insets: EdgeInsets(top: length, leading: length, bottom: length, trailing: length),
                content: self
            )
        )
    }
}

struct PaddingViewModifier<Content: View>: ViewModifier, ViewNodeBuilder {
    typealias Body = Never

    let edges: Edge.Set
    let insets: EdgeInsets?
    let content: Content

    func buildViewNode(in context: BuildContext) -> ViewNode {
        PaddingModifierViewNode(
            edges: edges,
            insets: insets,
            content: content,
            node: context.makeNode(from: content)
        )
    }
}

final class PaddingModifierViewNode: ViewModifierNode {
    private(set) var edges: Edge.Set
    // A nil value is reserved for paddingForIgnoredSafeArea. Plain padding
    // always supplies concrete values, even when its caller omitted a length.
    private var fixedInsets: EdgeInsets?

    var insets: EdgeInsets {
        if let fixedInsets {
            return fixedInsets
        }
        var physical = environment.unconsumedDisplaySideInsets
        physical.bottom = environment.displaySafeAreaInsets.bottom + environment.keyboardSafeAreaInset
        return physical
    }

    init<Content>(edges: Edge.Set, insets: EdgeInsets?, content: Content, node: ViewNode) where Content: View {
        self.edges = edges
        self.fixedInsets = insets
        super.init(contentNode: node, content: content)
    }

    override func update(from newNode: ViewNode) {
        guard let other = newNode as? PaddingModifierViewNode else {
            super.update(from: newNode)
            return
        }
        let paddingChanged = edges != other.edges || fixedInsets != other.fixedInsets
        edges = other.edges
        fixedInsets = other.fixedInsets
        if paddingChanged {
            Self.recordLayoutMutationRequiringAncestorPass()
            markNeedsLayout()
            invalidateNearestLayer()
            owner?.containerView?.setNeedsLayout()
        }
        super.update(from: newNode)
    }

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        let insets = self.insets
        var vertical = Float.zero
        var horizontal = Float.zero

        if self.edges.contains(.leading) {
            horizontal += insets.leading
        }
        if self.edges.contains(.trailing) {
            horizontal += insets.trailing
        }
        if self.edges.contains(.top) {
            vertical += insets.top
        }
        if self.edges.contains(.bottom) {
            vertical += insets.bottom
        }

        var proposalSize = proposal
        if let width = proposal.width {
            proposalSize.width = max(width - horizontal, 0)
        }

        if let height = proposal.height {
            proposalSize.height = max(height - vertical, 0)
        }

        let size = super.sizeThatFits(proposalSize)

        return Size(
            width: max(size.width + horizontal, 0),
            height: max(size.height + vertical, 0)
        )
    }

    override func performLayout() {
        let insets = self.insets
        // Child layout must be in local coordinates of this modifier node.
        var minX: Float = 0
        var maxX: Float = self.frame.width
        var minY: Float = 0
        var maxY: Float = self.frame.height

        if environment.layoutDirection == .leftToRight {
            if self.edges.contains(.leading) {
                minX += insets.leading
            }
            if self.edges.contains(.trailing) {
                maxX -= insets.trailing
            }
        } else {
            if self.edges.contains(.leading) {
                maxX -= insets.leading
            }
            if self.edges.contains(.trailing) {
                minX += insets.trailing
            }
        }
        if self.edges.contains(.top) {
            minY += insets.top
        }
        if self.edges.contains(.bottom) {
            maxY -= insets.bottom
        }

        let origin = Point(x: minX, y: minY)
        let width = max(maxX - minX, 0)
        let height = max(maxY - minY, 0)

        let proposal = ProposedViewSize(width: width, height: height)
        contentNode.place(
            in: origin,
            anchor: .topLeading,
            proposal: proposal
        )
    }
}
