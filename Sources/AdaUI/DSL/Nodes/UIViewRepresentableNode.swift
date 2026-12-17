//
//  UIViewRepresentableNode.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 07.06.2024.
//

import AdaInput
import AdaUtils
import Math

/// Enter a nested native control tree on the same keystroke that focuses its host.
protocol NestedTabTarget: ViewportTabTarget {}

final class UIViewRepresentableNode<Representable: UIViewRepresentable>: ViewNode, NestedTabTarget {
    // A native focus host may wrap a second declarative tree, such as a scaled preview.
    private var nestedFocus: UIFocusManager? {
        guard let view, view.subviews.count == 1 else { return nil }
        return (view.subviews.first as? any FocusedInputContainer)?.focusManager
    }

    func offerTab(_ event: KeyEvent) -> Bool {
        guard canBecomeFocused, let manager = nestedFocus else { return false }
        let order = manager.traversalOrder
        let backwards = event.modifiers.contains(.shift)
        let current = order.firstIndex { $0 === manager.focusedNode }
        let next = current.map { $0 + (backwards ? -1 : 1) } ?? (backwards ? order.count - 1 : 0)
        guard order.indices.contains(next) else {
            manager.focus(nil)
            return false
        }
        manager.focus(order[next])
        return true
    }

    override static var updatesEveryFrame: Bool { true }

    private(set) var view: Representable.ViewType?
    private var coordinator: Representable.Coordinator
    private(set) var representable: Representable

    init<Content: View>(
        representable: Representable,
        content: Content
    ) {
        self.representable = representable
        self.coordinator = representable.makeCoordinator()
        super.init(content: content)
    }

    override func performLayout() {
        let context = Representable.Context(environment: self.environment, coordinator: coordinator)

        if view == nil {
            self.view = representable.makeUIView(in: context)
        }

        guard let view else {
            return
        }

        if view.window !== owner?.window {
            view.window = owner?.window
        }

        view.frame = self.frame
        view.safeAreaInsets = self.environment.safeAreaInsets
        view.userInterfaceIdiom = self.environment.userInterfaceIdiom
        view.colorScheme = self.environment.colorScheme
        self.representable.updateUIView(view, in: context)
        view.layoutSubviews()
    }

    override func didMove(to parent: ViewNode?) {
        super.didMove(to: parent)
        if parent == nil {
            // A represented view can contain another UIContainerView and live
            // SceneViews. Detach its window hierarchy even while the view is retained.
            view?.window = nil
        }
    }

    override func hitTest(_ point: Point, with event: any InputEvent) -> ViewNode? {
        guard
            let view, view.isInteractionEnabled, !view.isHidden,
            view.hitTest(point, with: event) != nil
        else {
            return nil
        }
        return self
    }

    override var canBecomeFocused: Bool {
        view?.isInteractionEnabled == true && view?.acceptsKeyboardFocus == true
    }

    override func onFocusChanged(isFocused: Bool) {
        if !isFocused { nestedFocus?.focus(nil) }
        view?.onFocusChanged(isFocused: isFocused)
    }

    override func update(from newNode: ViewNode) {
        super.update(from: newNode)
        guard let newNode = newNode as? UIViewRepresentableNode<Representable> else {
            return
        }
        representable = newNode.representable
        markNeedsLayout()
        owner?.containerView?.setNeedsLayout()
        invalidateNearestLayer()
    }

    override func point(inside point: Point, with event: any InputEvent) -> Bool {
        if let view = self.view, view.point(inside: point, with: event) {
            return true
        }

        return super.point(inside: point, with: event)
    }

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        guard let view else {
            return proposal.replacingUnspecifiedDimensions()
        }

        let context = Representable.Context(environment: self.environment, coordinator: coordinator)
        return representable.sizeThatFits(proposal, view: view, context: context)
    }

    override func draw(with context: UIGraphicsContext) {
        view?.draw(with: context)
    }

    override func onReceiveEvent(_ event: any InputEvent) {
        guard view?.isInteractionEnabled == true else {
            return
        }
        view?.onEvent(event)
    }

    override func onKeyEvent(_ event: KeyEvent) {
        guard view?.isInteractionEnabled == true else {
            return
        }
        view?.onKeyEvent(event)
    }

    override func onTextInputEvent(_ event: TextInputEvent) {
        guard view?.isInteractionEnabled == true else {
            return
        }
        view?.onTextInputEvent(event)
    }

    override func onMouseEvent(_ event: MouseEvent) {
        guard let view, view.isInteractionEnabled else {
            return
        }
        let origin = absoluteFrame().origin
        view.onMouseEvent(
            MouseEvent(
                window: event.window,
                button: event.button,
                scrollDelta: event.scrollDelta,
                motionDelta: event.motionDelta,
                mousePosition: event.mousePosition - origin,
                phase: event.phase,
                modifierKeys: event.modifierKeys,
                time: event.time
            )
        )
    }

    override func onTouchesEvent(_ touches: Set<TouchEvent>) {
        guard let view, view.isInteractionEnabled else {
            return
        }
        let origin = absoluteFrame().origin
        view.onTouchesEvent(
            Set(
                touches.map { touch in
                    TouchEvent(window: touch.window, location: touch.location - origin, phase: touch.phase, time: touch.time, contactID: touch.contactID)
                }
            )
        )
    }

    override func update(_ deltaTime: TimeInterval) {
        guard let view else {
            return
        }

        view.updateHierarchy(deltaTime)
        if view.consumeNeedsDisplayInHierarchy() {
            owner?.containerView?.setNeedsDisplay(in: absoluteFrame())
        }
    }
}
