//
//  IDViewModifier.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 26.07.2024.
//

extension View {
    /// Binds a view’s identity to the given proxy value.
    public func id<H: Hashable>(_ identifier: H) -> some View {
        IDView(id: identifier, content: self)
    }
}

final class IDViewNodeModifier: ViewModifierNode {
    var identifier: AnyHashable?

    override func canUpdate(_ node: ViewNode) -> Bool {
        guard let other = node as? IDViewNodeModifier else {
            return false
        }
        return identifier == other.identifier && super.canUpdate(node)
    }

    override func update(from newNode: ViewNode) {
        guard let other = newNode as? IDViewNodeModifier else {
            super.update(from: newNode)
            return
        }

        // Root nodes can be updated directly without a parent's identity check.
        // A new explicit identity must also replace their stateful subtree.
        if identifier != other.identifier {
            contentNode.parent = nil
            contentNode = other.contentNode
        }
        self.identifier = other.identifier
        super.update(from: newNode)
    }

    override func findNodeById(_ id: AnyHashable) -> ViewNode? {
        return id == self.identifier ? self : nil
    }
}

struct IDView<V: View>: View, ViewNodeBuilder {
    typealias Body = Never

    let id: AnyHashable
    let content: V

    func buildViewNode(in context: BuildContext) -> ViewNode {
        let node = IDViewNodeModifier(contentNode: context.makeNode(from: content), content: content)
        node.identifier = id
        return node
    }
}

extension View {
    /// Uses the string you specify to identify the view.
    public func accessibilityIdentifier(_ identifier: String) -> some View {
        modifier(AccessibilityAttachmentModifier(identifier: identifier))
    }

    /// Supplies a human-readable name for a control, including controls whose label is an icon.
    public func accessibilityLabel(_ label: String) -> some View {
        modifier(AccessibilityAttachmentModifier(label: label))
    }
}

/// A view modifier that adds accessibility properties to the view
struct AccessibilityAttachmentModifier: ViewModifier, _ViewOutputsViewModifier {
    var identifier: String?
    var label: String?

    func body(content: Content) -> some View {
        return content
    }

    static func _makeView(
        for modifier: _ViewGraphNode<Self>,
        inputs: _ViewInputs,
        body: @escaping (_ViewInputs) -> _ViewOutputs
    ) -> _ViewOutputs {
        let newBody = modifier.value.body(content: _ModifiedContent(storage: .makeView(body)))
        var outputs = Body._makeView(_ViewGraphNode(value: newBody), inputs: inputs)
        _makeModifier(modifier, outputs: &outputs)
        return outputs
    }

    static func _makeListView(
        for modifier: _ViewGraphNode<Self>,
        inputs: _ViewListInputs,
        body: @escaping (_ViewListInputs) -> _ViewListOutputs
    ) -> _ViewListOutputs {
        let newBody = modifier.value.body(content: _ModifiedContent(storage: .makeViewList(body)))
        var outputs = Body._makeListView(_ViewGraphNode(value: newBody), inputs: inputs)
        for index in outputs.outputs.indices {
            _makeModifier(modifier, outputs: &outputs.outputs[index])
        }
        return outputs
    }

    static func _makeModifier(_ modifier: _ViewGraphNode<Self>, outputs: inout _ViewOutputs) {
        if let identifier = modifier[\.identifier].value { outputs.node.accessibilityIdentifier = identifier }
        if let label = modifier[\.label].value { outputs.node.accessibilityLabel = label }
    }
}
