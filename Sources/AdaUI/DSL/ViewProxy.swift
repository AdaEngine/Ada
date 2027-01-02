//
//  ViewProxy.swift
//  AdaEngine
//
//  Created by Codex on 20.05.2026.
//

import AdaUtils
import Math

@MainActor
protocol ViewProxyTarget: AnyObject {
    nonisolated var proxyTargetID: ObjectIdentifier { get }

    func layoutIfNeeded()
    func redraw()
    func setNeedsDisplay()
}

/// A public handle for requesting imperative updates from the current view node.
///
/// `ViewProxy` keeps `ViewNode` internal while allowing views to request layout
/// and redraw work through `@Environment(\.viewProxy)`.
public struct ViewProxy: Hashable, @unchecked Sendable {
    private weak var target: (any ViewProxyTarget)?
    private let targetID: ObjectIdentifier?

    /// Creates an empty proxy.
    public init() {
        self.target = nil
        self.targetID = nil
    }

    @MainActor
    init(target: any ViewProxyTarget) {
        self.target = target
        self.targetID = target.proxyTargetID
    }

    /// Forces the container to perform layout if it has pending layout work.
    @MainActor
    public func layoutIfNeeded() {
        target?.layoutIfNeeded()
    }

    /// Invalidates cached drawing for the view and schedules it for redraw.
    @MainActor
    public func redraw() {
        target?.redraw()
    }

    /// Marks the view's visible bounds as dirty.
    @MainActor
    public func setNeedsDisplay() {
        target?.setNeedsDisplay()
    }

    /// Focuses the first eligible control in the mounted view's subtree.
    @_spi(AdaEngine)
    @MainActor
    public func focusFirstControl() {
        guard let root = target as? ViewNode, let owner = root.owner else {
            return
        }
        var pending = [root]
        while let node = pending.popLast() {
            if node.canBecomeFocused {
                owner.requestFocus(for: node)
                return
            }
            pending.append(contentsOf: node.transientEnvironmentChildren.reversed())
        }
    }

    /// Captures the current control so a temporary popup can return keyboard focus on dismissal.
    @_spi(AdaEngine)
    @MainActor
    public func captureFocusRestoration() -> @MainActor () -> Void {
        guard let owner = (target as? ViewNode)?.owner,
              let container = owner.containerView as? any FocusedInputContainer,
              let focused = container.focusManager.focusedNode else {
            return {}
        }
        return { [weak owner, weak focused] in
            guard let owner, let focused, focused.owner === owner, focused.canBecomeFocused else {
                return
            }
            owner.requestFocus(for: focused)
        }
    }

    /// Brings this view into its nearest scroll viewport with minimal movement.
    @_spi(AdaEngine)
    @MainActor
    public func revealInScrollView() {
        guard let target = target as? ViewNode else {
            return
        }
        var ancestor = target.parent
        while let node = ancestor {
            if let scrollView = node as? ScrollViewNode {
                _ = scrollView.scrollToVisibleRect(Rect(origin: .zero, size: target.frame.size), in: target)
                return
            }
            ancestor = node.parent
        }
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.targetID == rhs.targetID
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(targetID)
    }
}

extension EnvironmentValues {
    /// A proxy for requesting layout and redraw work from the current view node.
    @Entry public var viewProxy: ViewProxy = ViewProxy()

    static let viewProxyKeyID = ObjectIdentifier(__Key_viewProxy.self)

    mutating func setLocalViewProxy(_ proxy: ViewProxy) {
        assignHashable(proxy, for: __Key_viewProxy.self)
    }
}

extension ViewNode: ViewProxyTarget {
    nonisolated var proxyTargetID: ObjectIdentifier {
        ObjectIdentifier(self)
    }

    func layoutIfNeeded() {
        owner?.containerView?.layoutIfNeeded()
    }

    func redraw() {
        invalidateNearestLayer()
        owner?.containerView?.setNeedsDisplay(in: visualAbsoluteFrame())
    }

    func setNeedsDisplay() {
        owner?.containerView?.setNeedsDisplay(in: visualAbsoluteFrame())
    }
}
