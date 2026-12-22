//
//  UIComponent.swift
//  AdaEngine
//
//  Created by vladislav.prusakov on 19.08.2024.
//

import AdaECS
import AdaRender
import AdaUtils
import Foundation

/// - Warning: Work in progress component
@Component
public struct UIComponent: Sendable, Codable {
    /// Behaviour how to draw view on screen
    public enum Behaviour: String, Codable, Sendable {
        /// Always render on top of scene.
        case overlay

        /// Render UI elements in camera
        case `default`
        /// A live surface in the scene, measured in metres.
        case worldSpace
    }

    private let storage: UIComponentStorage
    public var placement = WorldSpaceUI()
    package var instanceID: ObjectIdentifier { ObjectIdentifier(storage) }
    public var source: UIComponentSource? { storage.source }

    /// Resolve once per component instance. Script roots may expand to multiple local panels.
    @MainActor
    package func panelBuilder(runtime: UIComponentRuntime?, owner: Entity) throws -> @MainActor (WorldSpaceUI) throws -> [Attachment] {
        let view: AnyView
        if let source {
            guard let runtime else { throw UIDiagnostic("World Space requires a UI runtime for file sources.") }
            view = try runtime.makeView(source: source, context: scriptBindingContext)
        } else {
            view = AnyView(EmptyView())
        }
        return { placement in
            guard placement.isValid else { throw UIDiagnostic("Invalid physical UI dimensions.") }
            let generation = view.panelGeneration
            if let group = view.spatialGroup {
                return try group.make().map { child in
                    var item = child.parent(owner)
                    item.generation = generation
                    item.sourceID = instanceID
                    item.testsDepth = placement.depthTest && child.testsDepth
                    item.interactive = placement.interactive && child.interactive
                    if placement.billboard == .camera { item.facing = .camera }
                    return item
                }
            }
            var item = Attachment(id: owner.id) { view }
                .parent(owner)
                .frame(width: placement.width, height: placement.height)
                .pointsPerMeter(placement.pointsPerMeter)
                .billboard(placement.billboard)
                .depthTest(placement.depthTest)
                .allowsHitTesting(placement.interactive)
            item.supplied = storage.suppliedView
            item.sourceID = instanceID
            item.generation = generation
            return [item]
        }
    }

    /// Entity-owned data for source-backed script bindings, including binding diagnostics.
    @MainActor public var scriptBindingContext: UIBindingContext? { storage.bindingData()?.context }

    @MainActor package func synchronizeScriptBindings(
        read: (UIScriptFieldBinding) throws -> UIScriptFieldSnapshot,
        write: (UIScriptFieldBinding, UIValue) throws -> Void
    ) {
        guard let source else {
            return
        }
        storage.bindingData()?.synchronize(mappings: source.scriptBindings, read: read, write: write)
    }

    @MainActor package func dispatchScriptActions(
        owner: (UIScriptActionBinding) throws -> UIScriptActionOwner,
        invoke: (UIScriptActionBinding, [String: UIValue]) throws -> Void
    ) {
        guard let source else {
            return
        }
        storage.bindingData()?.dispatch(mappings: source.scriptActions, owner: owner, invoke: invoke)
    }

    @MainActor public var view: UIView {
        do { return try storage.resolve(runtime: nil) } catch { return UIContainerView(rootView: Text(error.localizedDescription).foregroundColor(.red)) }
    }

    /// Resolves a serialized source using the current world's UI services.
    @MainActor public func resolveView(runtime: UIComponentRuntime?) throws -> UIView {
        try storage.resolve(runtime: runtime)
    }
    public let behaviour: Behaviour
    public let windowRef: WindowRef

    @MainActor
    public init<V: View>(
        view: V,
        behaviour: Behaviour,
        windowRef: WindowRef = .primary
    ) {
        let container = UIContainerView(rootView: view)
        container.backgroundColor = .clear
        self.storage = UIComponentStorage(view: container)
        self.behaviour = behaviour
        self.windowRef = windowRef
    }

    public init(
        view: UIView,
        behaviour: Behaviour,
        windowRef: WindowRef = .primary
    ) {
        self.storage = UIComponentStorage(view: view)
        self.behaviour = behaviour
        self.windowRef = windowRef
    }
}

extension UIComponent {
    public init(source: UIComponentSource, behaviour: Behaviour = .overlay, windowRef: WindowRef = .primary) {
        storage = UIComponentStorage(source: source, worldSpace: behaviour == .worldSpace)
        self.behaviour = behaviour
        self.windowRef = windowRef
    }

    private enum CodingKeys: String, CodingKey { case source, behaviour, windowRef }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            source: try container.decodeIfPresent(UIComponentSource.self, forKey: .source) ?? UIComponentSource(from: decoder),
            behaviour: try container.decodeIfPresent(Behaviour.self, forKey: .behaviour) ?? .overlay,
            windowRef: try container.decodeIfPresent(WindowRef.self, forKey: .windowRef) ?? .primary
        )
        if behaviour == .worldSpace {
            placement = try WorldSpaceUI(from: decoder)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        guard let source else {
            throw EncodingError.invalidValue(self, .init(codingPath: encoder.codingPath, debugDescription: "Only source-backed UIComponent values can be serialized."))
        }
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(source, forKey: .source)
        try container.encode(behaviour, forKey: .behaviour)
        try container.encode(windowRef, forKey: .windowRef)
        if behaviour == .worldSpace { try placement.encode(to: encoder) }
    }
}
