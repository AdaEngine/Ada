//
//  ViewTuple.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 07.06.2024.
//

/// A View created from a swift tuple of View values.
@MainActor
@frozen @preconcurrency
public struct ViewTuple<Content>: View {
    public typealias Body = Never
    public var body: Never { fatalError("Unreachable code") }

    public let value: Content

    public init(value: Content) {
        self.value = value
    }

    @MainActor
    public static func _makeView(_ view: _ViewGraphNode<Self>, inputs: _ViewInputs) -> _ViewOutputs {
        let listInputs = _ViewListInputs(input: inputs)
        let outputs = Self._makeListView(view, inputs: listInputs)

        let node = LayoutViewContainerNode(
            layout: inputs.layout,
            content: view.value,
            nodes: outputs.outputs.map(\.node)
        )
        node.isVirtual = true
        node.updateEnvironment(inputs.environment)
        inputs.registerNodeForStorages(node)
        return _ViewOutputs(node: node)
    }

    @MainActor
    public static func _makeListView(_ view: _ViewGraphNode<Self>, inputs: _ViewListInputs) -> _ViewListOutputs {
        let value = view.value.value
        let mirror = Mirror(reflecting: value)
        let children = mirror.children
        // Only a real tuple has fixed independent elements. For a custom
        // mirror, read every child before any of the views can mutate it.
        guard mirror.displayStyle == .tuple, !(value is CustomReflectable) else {
            let views = children.compactMap { $0.value as? any View }
            return _ViewListOutputs(outputs: views.map { Self.makeView($0, inputs: inputs.input) })
        }
        var outputs: [_ViewOutputs] = []
        outputs.reserveCapacity(children.underestimatedCount)
        for child in children {
            if let value = child.value as? any View {
                outputs.append(Self.makeView(value, inputs: inputs.input))
            }
        }
        return _ViewListOutputs(outputs: outputs)
    }

    @MainActor
    private static func makeView<V: View>(_ view: V, inputs: _ViewInputs) -> _ViewOutputs {
        return V._makeView(_ViewGraphNode(value: view), inputs: inputs)
    }
}

@MainActor
protocol AnyViewTuple {
    var firstElementType: Any.Type? { get }
}

extension ViewTuple: AnyViewTuple {
    var firstElementType: Any.Type? {
        Mirror(reflecting: value).children.first.map { type(of: $0.value) }
    }
}
