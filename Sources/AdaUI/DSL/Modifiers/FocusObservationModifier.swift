extension View {
    /// Observes transitions into and out of a control, including focusable descendants.
    @_spi(Internal) public func onContainedFocusChange(_ action: @escaping (Bool) -> Void) -> some View {
        modifier(FocusObservationModifier(content: self, action: action))
    }
}

private struct FocusObservationModifier<Content: View>: ViewModifier, ViewNodeBuilder {
    typealias Body = Never
    let content: Content
    let action: (Bool) -> Void

    func buildViewNode(in context: BuildContext) -> ViewNode {
        FocusObservationNode(content: content, node: context.makeNode(from: content), action: action)
    }
}

final class FocusObservationNode: ViewModifierNode {
    private var action: (Bool) -> Void

    init(content: some View, node: ViewNode, action: @escaping (Bool) -> Void) {
        self.action = action
        super.init(contentNode: node, content: content)
    }

    override func update(from newNode: ViewNode) {
        guard let node = newNode as? FocusObservationNode else { return }
        action = node.action
        super.update(from: newNode)
    }

    func report(_ isFocused: Bool) { action(isFocused) }
}
