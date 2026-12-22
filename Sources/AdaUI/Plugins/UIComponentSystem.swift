//
//  UISystem.swift
//  AdaEngine
//
//  Created by vladislav.prusakov on 19.08.2024.
//

import AdaECS
import AdaInput
import AdaRender
import AdaTransform
import AdaUtils
import Math

/// Window parents retain their children after the owning ECS entity is removed.
/// Track mounts per world so scene replacement also releases its old overlays.
struct UIOverlayMounts: Resource {
    var views: [ObjectIdentifier: UIView] = [:]
    var active: Set<ObjectIdentifier> = []
}

@PlainSystem
public struct UIComponentSystem: Sendable {
    @Query<Entity, UIComponent, GlobalTransform>
    private var uiComponents

    @Query<Camera>
    private var cameras

    @ResMut
    private var input: Input

    @Res<DeltaTime>
    private var deltaTime

    @Res<WindowManagerResource>
    private var windowManager

    @ResMut<UIWindowPendingDrawViews>
    private var pendingViews

    @ResMut<UIRedrawRequest>
    private var redrawRequest

    @ResMut<UIOverlayMounts>
    private var overlays

    @Res<PrimaryWindowId>
    private var primaryWindowId

    public init(world _: World) {}

    @MainActor
    public func update(context _: UpdateContext) async {
        overlays.active.removeAll(keepingCapacity: true)
        self.uiComponents.forEach { entity, component, transform in
            update(
                entity: entity,
                component: component,
                globalTransform: transform,
                deltaTime: deltaTime.deltaTime
            )
        }
        for (id, view) in overlays.views where !overlays.active.contains(id) {
            let windowID = view.window?.id
            view.removeFromParentView()
            overlays.views.removeValue(forKey: id)
            if let windowID {
                redrawRequest.request(windowID)
            } else {
                redrawRequest.needsRedraw = true
            }
        }
    }
}

extension UIComponentSystem {
    @MainActor
    @inline(__always)
    private func update(
        entity: Entity,
        component: UIComponent,
        globalTransform: GlobalTransform,
        deltaTime: TimeInterval
    ) {
        guard component.behaviour != .worldSpace else {
            return
        }
        let view: UIView
        do {
            let runtime = entity.world?.getResource(UIComponentRuntimeResource.self)?.runtime
            view = try component.resolveView(runtime: runtime)
        } catch { return }
        let behaviour = component.behaviour

        if let viewOwner = (view as? ViewOwner) {
            var environment = EnvironmentValues()
            environment.entity = entity
            environment.windowManager = windowManager.windowManager
            if let world = entity.world {
                environment.world = world
            }
            viewOwner.updateEnvironment(environment)
        }

        switch behaviour {
        case .worldSpace:
            return
        case .overlay:
            if let window = windowManager
                .windowManager
                .windows[component.windowRef.getWindowId(from: primaryWindowId)] {
                // Do not assign `view.window` before `addSubview`: `UIWindow.addSubview`
                // treats `view.window === self` as “already added” and asserts.
                if view.parentView !== window {
                    view.autoresizingRules = [.flexibleWidth, .flexibleHeight]
                    window.addSubview(view)
                }
                let id = ObjectIdentifier(view)
                overlays.active.insert(id)
                if overlays.views[id] == nil { overlays.views[id] = view }
                // Overlay must match the window bounds during live resize. Using only
                // `sizeThatFits` can under-fill the window while layout is settling, which
                // breaks UI draw/compositing atop the scene (black or empty content region).
                let newFrame = Rect(origin: .zero, size: window.frame.size)
                if view.frame != newFrame {
                    view.frame = newFrame
                    view.layoutSubviews()
                    redrawRequest.request(window.id)
                }
            }
        case .default:
            if view.transform3D != globalTransform.matrix {
                view.transform3D = globalTransform.matrix
                view.setNeedsDisplay()
            }
        }

        let events = input.getInputEvents()
        for event in events where event.window == component.windowRef.getWindowId(from: primaryWindowId) {
            guard view.canRespondToAction(event) else {
                continue
            }

            let hit = view.findFirstResponder(for: event)
            if let hit, hit !== view.window {
                if case .overlay = behaviour {
                    if view.window?.blocksScenePicking(for: event) == true {
                        input.blockScenePicking(for: event)
                    }
                } else {
                    input.blockScenePicking(for: event)
                }
            }
            let responder = hit ?? view
            responder.onEvent(event)
        }

        for (pointer, position) in input.pointerLocations where pointer.windowID == component.windowRef.getWindowId(from: primaryWindowId) {
            if case .overlay = behaviour {
                if view.window?.blocksScenePicking(pointer: pointer, at: position) == true {
                    input.blockScenePicking(for: pointer)
                }
            } else {
                let event = MouseEvent(window: pointer.windowID, button: .none, mousePosition: position, phase: .changed, modifierKeys: [], time: 0)
                if view.findFirstResponder(for: event) != nil {
                    input.blockScenePicking(for: pointer)
                }
            }
        }

        view.update(deltaTime)

        if view.consumeNeedsDisplay() {
            redrawRequest.request(component.windowRef.getWindowId(from: primaryWindowId))
        }
    }
}

extension EnvironmentValues {
    /// The world where view attached.
    @_spi(Internal) @Entry public package(set) var world: World?

    /// The game scene where view attached.
    @Entry internal var entity: Entity?

    @Entry internal var input: Ref<Input>?

    /// The windowManager where view attached.
    @_spi(Internal) @Entry public package(set) var windowManager: UIWindowManager?
}
