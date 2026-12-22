import AdaApp
import AdaECS
import AdaInput
import AdaRender
import AdaSpatial
import AdaUI
import AdaUtils
import Math

/// Installs camera rendering and input for world-space UI in a window or SceneView.
/// ImmersiveSpace drives the same session from the compositor.
public struct ScenePanelPlugin: Plugin {
    public let interactive: Bool
    public init(interactive: Bool = true) { self.interactive = interactive }

    @MainActor public func setup(in app: AppWorlds) {
        app.addPlugin(SpatialUIPlugin(camera: true))
        app.insertResource(PanelInteraction(enabled: interactive))
        app.insertResource(ScenePanelPicking())
        app.addSystem(ScenePanelSystem.self, on: .preUpdate)
    }
}

/// Read-only owner picking for editors, including display-only panels.
@MainActor
public final class ScenePanelPicking: Resource {
    weak var session: SpatialSession?

    public func owner(at ray: Ray) -> Entity.ID? {
        session?.owner(at: ray)
    }
}

private struct PanelInteraction: Resource {
    let enabled: Bool
}

@PlainSystem(dependencies: [.after(InputEventParseSystem.self)])
struct ScenePanelSystem {
    @ResMut<Input> private var input
    @Res<DeltaTime?> private var delta
    @Res<PanelInteraction> private var interaction
    @Query<Entity, Camera> private var cameras
    @Query<UIComponent> private var components
    @Local private var session: SpatialSession?

    init(world _: World) {}

    @MainActor func update(context: UpdateContext) async {
        var active: (Camera, Transform3D)?
        cameras.forEach { entity, camera in
            if camera.isActive && (active == nil || camera.renderOrder > (active?.0.renderOrder ?? 0)) {
                active = (camera, SpatialHit.matrix(entity))
            }
        }
        guard let active else {
            session?.interrupt()
            context.world.getResource(ScenePanelPicking.self)?.session = nil
            context.world.insertResource(SpatialUIFrame())
            return
        }
        if session == nil {
            var needed = false
            components.forEach { if $0.behaviour == .worldSpace { needed = true } }
            guard needed else {
                return
            }
            session = SpatialSession(SpatialView { _ in }, in: context.world)
        }
        context.world.getResource(ScenePanelPicking.self)?.session = session
        var events: Input? = interaction.enabled ? input : nil
        session?.tick(delta: delta?.deltaTime ?? 0, camera: active, pointerInput: &events)
        if let events { input = events }
    }
}

@MainActor
final class ScenePanelSources {
    private struct Key: Hashable {
        let entity: Entity.ID
        let component: ObjectIdentifier
    }

    private struct Entry: Equatable {
        let key: Key
        let placement: WorldSpaceUI
    }

    private struct PanelID: Hashable {
        let entity: Entity.ID
        let id: AnyHashable
    }

    private typealias Builder = @MainActor (WorldSpaceUI) throws -> [Attachment]
    private var builders: [Key: Builder] = [:]
    private var keys: [Entry] = []
    private weak var runtime: UIComponentRuntime?

    func clear() {
        builders.removeAll()
        keys.removeAll()
    }

    func refresh(in world: World) -> Bool {
        let service = world.getResource(UIComponentRuntimeResource.self)?.runtime
        var changed = false
        if runtime !== service {
            runtime = service
            clear()
            changed = true
        }
        var next: [Entry] = []
        for entity in world.performQuery(EntityQuery(where: .has(UIComponent.self))) {
            guard let ui = entity.components[UIComponent.self], ui.behaviour == .worldSpace,
                  entity.isSpatiallyActive(in: world) else { continue }
            let key = Key(entity: entity.id, component: ui.instanceID)
            next.append(Entry(key: key, placement: ui.placement))
            if builders[key] == nil {
                do {
                    builders[key] = try ui.panelBuilder(runtime: service, owner: entity)
                } catch {
                    report(error, entity: key.entity)
                    builders[key] = { _ in [] }
                }
            }
        }
        guard keys != next else {
            return changed
        }
        keys = next
        let keep = Set(next.map(\.key))
        builders = builders.filter { keep.contains($0.key) }
        return true
    }

    func declarations() -> [Attachment] {
        var result: [Attachment] = []
        for entry in keys {
            let key = entry.key
            do {
                for var panel in try builders[key]?(entry.placement) ?? [] {
                    panel.id = PanelID(entity: key.entity, id: panel.id)
                    result.append(panel)
                }
            } catch {
                report(error, entity: key.entity)
            }
        }
        return result
    }

    private func report(_ error: Error, entity: Entity.ID) {
        RuntimeLogStore.shared.append(level: "error", label: "AdaUI", message: "Panel \(entity) · \(error)")
    }
}
