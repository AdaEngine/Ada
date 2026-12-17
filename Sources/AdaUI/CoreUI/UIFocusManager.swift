//
//  UIFocusManager.swift
//  AdaEngine
//
//  Created by vladislav.prusakov on 30.07.2024.
//

@MainActor
final class UIFocusManager {
    private weak var rootNode: ViewNode?
    private(set) var focusedNode: ViewNode?

    init(rootNode: ViewNode? = nil) {
        self.rootNode = rootNode
    }

    func setRootNode(_ node: ViewNode) {
        self.rootNode = node
    }

    func focus(_ node: ViewNode?) {
        guard focusedNode !== node else {
            return
        }

        let previousObservers = observers(containing: focusedNode)
        let nextObservers = observers(containing: node)
        focusedNode?.onFocusChanged(isFocused: false)
        focusedNode = node
        focusedNode?.onFocusChanged(isFocused: true)
        for observer in previousObservers where !nextObservers.contains(where: { $0 === observer }) {
            observer.report(false)
        }
        for observer in nextObservers where !previousObservers.contains(where: { $0 === observer }) {
            observer.report(true)
        }
    }

    private func observers(containing node: ViewNode?) -> [FocusObservationNode] {
        var current = node
        var observers: [FocusObservationNode] = []
        while let node = current {
            if let observer = node as? FocusObservationNode { observers.append(observer) }
            current = node.parent
        }
        return observers
    }

    func focusNext() {
        advanceFocus(forward: true)
    }

    func focusPrevious() {
        advanceFocus(forward: false)
    }

    var traversalOrder: [ViewNode] {
        guard let root = rootNode else {
            return []
        }
        var focusableNodes: [ViewNode] = []
        collectFocusableNodes(from: root, into: &focusableNodes)
        return focusableNodes
    }

    private func advanceFocus(forward: Bool) {
        let focusableNodes = traversalOrder

        guard !focusableNodes.isEmpty else {
            return
        }

        let currentIndex = focusableNodes.firstIndex(where: { $0 === focusedNode })

        let nextIndex: Int
        if let currentIndex {
            if forward {
                nextIndex = (currentIndex + 1) % focusableNodes.count
            } else {
                nextIndex = (currentIndex - 1 + focusableNodes.count) % focusableNodes.count
            }
        } else {
            nextIndex = forward ? 0 : focusableNodes.count - 1
        }

        focus(focusableNodes[nextIndex])
    }

    private func collectFocusableNodes(from node: ViewNode, into result: inout [ViewNode]) {
        if node.canBecomeFocused {
            result.append(node)
        }

        if let presentation = node as? PresentationInputProviding {
            for child in presentation.inputContentNodes { collectFocusableNodes(from: child, into: &result) }
        } else if let rootNode = node as? ViewRootNode {
            collectFocusableNodes(from: rootNode.contentNode, into: &result)
        } else if let container = node as? ViewContainerNode {
            for child in container.nodes {
                collectFocusableNodes(from: child, into: &result)
            }
        } else if let modifier = node as? ViewModifierNode {
            collectFocusableNodes(from: modifier.contentNode, into: &result)
        }
    }
}
