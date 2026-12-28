//
//  Graph.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 27.06.2024.
//

import AdaUtils

#if canImport(Glibc)
    import Glibc
#elseif canImport(Darwin)
    import Darwin.C
#else
    import Foundation
#endif
#if os(Windows)
    import WinSDK
#endif

@MainActor
final class ViewGraph {
    private static var viewsTypeToDebug: Set<ObjectIdentifier> = []

    static func registerViewToDebugUpdate<V: View>(_: V.Type) {
        viewsTypeToDebug.insert(ObjectIdentifier(V.self))
    }

    static func shouldNotifyAboutChanges(_ content: any View.Type) -> Bool {
        viewsTypeToDebug.contains(ObjectIdentifier(content))
    }
}

@MainActor
public struct _ViewInputs {
    var layout: any Layout = VStackLayout()
    var environment: EnvironmentValues
    var propertyStorages: [PropertyStoragable] = []

    /// Accumulated environment transform from `.environment()` / `.transformEnvironment()` modifiers
    /// in the current modifier chain. Set by `_ViewInputsViewModifier._makeModifier` and consumed by
    /// `_ViewInputsViewModifier._makeView` to store on the resulting node.
    var pendingEnvironmentTransform: ((inout EnvironmentValues) -> Void)?

    // The tree owns parent links. Only the environment needs to travel
    // through the many copies made while resolving child inputs.
    init(parentNode: ViewNode?, environment: EnvironmentValues? = nil) {
        self.environment = environment ?? parentNode?.environment ?? EnvironmentValues()
    }

    func makeNode<T: View>(from content: T) -> ViewNode {
        T._makeView(_ViewGraphNode(value: content), inputs: self).node
    }

    /// Discover wrappers and allocate state only on the first binding in this view.
    func resolveViewStorages<T: View>(in content: T) -> (inputs: Self, stateContainer: ViewStateContainer?) {
        var container: ViewStateContainer?
        let inputs = resolveStorages(in: content) {
            if let container {
                return container
            }
            let created = ViewStateContainer()
            container = created
            return created
        }
        return (inputs, container)
    }

    /// Rebinding an existing node must use its original container. Styles can omit state.
    func resolveStorages<T>(in content: T, stateContainer: ViewStateContainer? = nil) -> Self {
        resolveStorages(in: content) { stateContainer }
    }

    private func resolveStorages<T>(in content: T, getStateContainer: () -> ViewStateContainer?) -> Self {
        var newSelf = self
        var stateOrdinal = 0

        for (label, property) in Mirror(reflecting: content).children {
            guard let storagable = property as? PropertyStoragable else {
                continue
            }

            if let bindable = property as? ViewStateBindable {
                guard let stateContainer = getStateContainer() else { continue }
                let key = ViewStatePropertyKey(
                    ordinal: stateOrdinal,
                    label: label ?? "",
                    valueType: bindable.stateValueType
                )
                stateOrdinal += 1

                bindable.bind(to: stateContainer, key: key)
            }

            let storage = storagable.storage
            if let env = storage as? ViewContextStorage {
                env.values = self.environment
            }
            storage.propertyName = label ?? ""
            newSelf.propertyStorages.append(storagable)
        }
        return newSelf
    }

    /// Inflate all found storages to view node.
    @MainActor
    func registerNodeForStorages(_ node: ViewNode, resolvedType: (any View.Type)? = nil) {
        // A builder may return a child node. Discovery on the parent says
        // nothing about the properties of that child.
        if let resolvedType {
            node.resolvedWithoutProperties = propertyStorages.isEmpty && type(of: node.content) == resolvedType
        }
        for storage in propertyStorages {
            if let viewContextStorage = storage.storage as? ViewContextStorage {
                viewContextStorage.values = node.environment
            }
            storage.storage.registerNodeToUpdate(node)
        }
    }
}

/// Contains resolved view node.
@MainActor
public struct _ViewOutputs {
    let node: ViewNode
}

/// Contains information for make list of views.
public struct _ViewListInputs {
    let input: _ViewInputs
}

/// Contains list of resolved view nodes.
public struct _ViewListOutputs {
    var outputs: [_ViewOutputs]
}

public struct _ViewGraphNode<Value>: Equatable {
    let value: Value

    subscript<U>(keyPath: KeyPath<Value, U>) -> _ViewGraphNode<U> {
        _ViewGraphNode<U>(value: self.value[keyPath: keyPath])
    }

    public static func == (lhs: _ViewGraphNode<Value>, rhs: _ViewGraphNode<Value>) -> Bool where Value: Equatable {
        lhs.value == rhs.value
    }

    public static func == (lhs: _ViewGraphNode<Value>, rhs: _ViewGraphNode<Value>) -> Bool {
        // if its pod, we can compare it together using memcmp.
        if _isPOD(Value.self) {
            let memSize = MemoryLayout<Value>.size
            return unsafe withUnsafePointer(to: lhs.value) { lhsPtr in
                unsafe withUnsafePointer(to: rhs.value) { rhsPtr in
                    unsafe memcmp(lhsPtr, rhsPtr, memSize) == 0
                }
            }
        } else {
            // For another hand we should compare it using reflection or smth else
            return false
        }
    }
}
