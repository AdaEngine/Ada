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

/// Only for built-ins whose direct stored properties cannot be state or
/// environment wrappers. Child views still discover their own properties.
private protocol NoDirectViewProperties {}

extension ModifiedContent: NoDirectViewProperties {}
extension _ModifiedContent: NoDirectViewProperties {}
extension LazyVStack: NoDirectViewProperties {}
extension HStack: NoDirectViewProperties {}
extension VStack: NoDirectViewProperties {}
extension ZStack: NoDirectViewProperties {}
extension Canvas: NoDirectViewProperties {}
extension Color: NoDirectViewProperties {}
extension Text: NoDirectViewProperties {}
extension Spacer: NoDirectViewProperties {}
extension EmptyView: NoDirectViewProperties {}

/// These wrappers expose their contained value directly. A view can itself
/// be a property wrapper, in which case reflection must still discover its label.
@MainActor
private protocol DirectPropertyCheck {
    var needsPropertyScan: Bool { get }
}

extension Optional: DirectPropertyCheck where Wrapped: View {
    fileprivate var needsPropertyScan: Bool {
        guard let value = self else {
            return false
        }
        return value is PropertyStoragable
    }
}

extension ViewTuple: DirectPropertyCheck {
    fileprivate var needsPropertyScan: Bool {
        value is PropertyStoragable || self is CustomReflectable
    }
}

extension IDView: DirectPropertyCheck {
    fileprivate var needsPropertyScan: Bool {
        content is PropertyStoragable || id is PropertyStoragable || self is CustomReflectable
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

    /// A new view owns its state. Create the container only at the first state
    /// wrapper so a single traversal can discover and bind every property.
    func resolveViewStorages<T>(in content: T) -> (Self, ViewStateContainer?) {
        var container: ViewStateContainer?
        let inputs = resolveStorages(in: content, container: &container, createIfNeeded: true)
        return (inputs, container)
    }

    /// Rebinding uses the mounted owner's container. Intermediate views that
    /// have no owner may forward environment properties but cannot bind state.
    func resolveStorages<T>(in content: T, stateContainer: ViewStateContainer? = nil) -> Self {
        var container = stateContainer
        return resolveStorages(in: content, container: &container, createIfNeeded: false)
    }

    private func resolveStorages<T>(
        in content: T,
        container: inout ViewStateContainer?,
        createIfNeeded: Bool
    ) -> Self {
        if content is NoDirectViewProperties && !(content is CustomReflectable) {
            return self
        }
        if let wrapper = content as? DirectPropertyCheck, !wrapper.needsPropertyScan {
            return self
        }
        var inputs = self
        var stateOrdinal = 0
        for (label, property) in Mirror(reflecting: content).children {
            guard let wrapper = property as? PropertyStoragable else {
                continue
            }
            if let bindable = wrapper as? ViewStateBindable {
                if container == nil && createIfNeeded {
                    container = ViewStateContainer()
                }
                guard let container else {
                    continue
                }
                let key = ViewStatePropertyKey(
                    ordinal: stateOrdinal,
                    label: label ?? "",
                    valueType: bindable.stateValueType
                )
                stateOrdinal += 1
                bindable.bind(to: container, key: key)
            }
            let storage = wrapper.storage
            if let context = storage as? ViewContextStorage {
                context.values = environment
            }
            storage.propertyName = label ?? ""
            inputs.propertyStorages.append(wrapper)
        }
        return inputs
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
