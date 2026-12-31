extension View {
    /// Observes the start of a primary click or touch while preserving nested controls' input and focus.
    public func onPrimaryInteraction(perform action: @escaping () -> Void) -> some View {
        modifier(PrimaryInteractionModifier(content: self, action: action))
    }
}

private struct PrimaryInteractionModifier<Content: View>: ViewModifier, ViewNodeBuilder {
    typealias Body = Never
    let content: Content
    let action: () -> Void

    func buildViewNode(in context: BuildContext) -> ViewNode {
        PrimaryInteractionNode(contentNode: context.makeNode(from: content), content: content, action: action)
    }
}

private final class PrimaryInteractionNode: ViewModifierNode {
    private(set) var action: () -> Void

    init<Content: View>(contentNode: ViewNode, content: Content, action: @escaping () -> Void) {
        self.action = action
        super.init(contentNode: contentNode, content: content)
    }

    override func update(from newNode: ViewNode) {
        super.update(from: newNode)
        if let node = newNode as? PrimaryInteractionNode {
            action = node.action
        }
    }
}

extension ViewNode {
    /// Hit testing also serves inspection and layout. Notify observers only when the
    /// container dispatches a real press, from the innermost observer outwards.
    func notifyPrimaryInteraction() {
        var current: ViewNode? = self
        while let node = current {
            current = node.parent
            (node as? PrimaryInteractionNode)?.action()
        }
    }
}
