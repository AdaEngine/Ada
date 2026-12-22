@_spi(AdaEngine) import AdaEngine
import Math
import Testing

@testable import AdaEditor

@Suite("Editor Gizmos")
@MainActor
struct EditorGizmoTests {
    @Test("loader preserves editor entity id mapping")
    func loaderPreservesEditorEntityIDMapping() {
        let world = World(name: "EditorGizmoLoader")
        let result = EditorSceneFileLoader.load(content: sceneYAML, into: world)

        #expect(result.entityCount == 2)
        #expect(result.entitiesByEditorID["root"] != nil)
        #expect(result.entitiesByEditorID["light"] != nil)
        if let rootRuntimeID = result.entitiesByEditorID["root"] {
            #expect(result.editorIDsByEntityID[rootRuntimeID] == "root")
        }
    }

    @Test("YAML helper adds editor gizmo without removing unknown components")
    func yamlHelperAddsEditorGizmo() throws {
        let updated = try EditorSceneYAMLDocument.upsertGizmo(
            EditorGizmo(name: "Lamp", kind: .light, isEnabled: true, size: 1.5),
            entityID: "light",
            in: sceneYAML
        )

        let decodedGizmoPayload = try EditorSceneYAMLDocument.componentPayload(named: EditorSceneYAMLDocument.editorGizmoComponentName, entityID: "light", in: updated)
        let gizmoPayload = try #require(decodedGizmoPayload)
        #expect(gizmoPayload["name"] as? String == "Lamp")
        #expect(gizmoPayload["kind"] as? String == "light")
        #expect(gizmoPayload["size"] as? Double == 1.5 || gizmoPayload["size"] as? Float == 1.5)
        #expect(try EditorSceneYAMLDocument.componentPayload(named: "Example.UnknownComponent", entityID: "light", in: updated) != nil)
    }

    @Test("YAML helper updates transform payload")
    func yamlHelperUpdatesTransform() throws {
        let updated = try EditorSceneYAMLDocument.upsertTransform(
            Transform(rotation: Quat(x: 0, y: 0, z: 0.707, w: 0.707), scale: Vector3(2, 3, 4), position: Vector3(5, 6, 7)),
            entityID: "root",
            in: sceneYAML
        )

        let decodedPayload = try EditorSceneYAMLDocument.componentPayload(named: EditorSceneYAMLDocument.transformComponentName, entityID: "root", in: updated)
        let payload = try #require(decodedPayload)
        #expect(payload["position"] as? [Double] == [5, 6, 7] || payload["position"] as? [Float] == [5, 6, 7])
        #expect(payload["scale"] as? [Double] == [2, 3, 4] || payload["scale"] as? [Float] == [2, 3, 4])
    }

    @Test("EditorGizmo decodes from scene YAML")
    func editorGizmoDecodesFromSceneYAML() {
        let world = World(name: "EditorGizmoDecode")
        let result = EditorSceneFileLoader.load(content: sceneYAMLWithGizmo, into: world)
        let entity = result.entitiesByEditorID["root"].flatMap { world.getEntityByID($0) }
        let gizmo = entity?.components[EditorGizmo.self]

        #expect(gizmo?.name == "Root Gizmo")
        #expect(gizmo?.kind == .custom)
        #expect(gizmo?.isEnabled == true)
    }

    @Test("Scene transform strokes use filled geometry with their logical width")
    func sceneHandleStrokeGeometry() throws {
        let size = Size(width: 640, height: 480)
        let viewport = EditorSceneViewportModel()
        let gizmo = try #require(EditorTransformGizmo(
            tool: .translate,
            transform: Transform(),
            parent: .identity,
            camera: viewport.cameraState(for: size),
            size: size,
            is2D: true
        ))
        var context = UIGraphicsContext()
        gizmo.draw(in: &context, highlighted: nil, only: .x, strokeAppearance: .sceneViewport)
        let fills = context.getDrawCommands().compactMap { command -> Path? in
            guard case let .drawPath(path, _, .fill) = command else {
                return nil
            }
            return path
        }
        #expect(fills.count == 3)
        let outline = try #require(fills.first)
        let stroke = try #require(fills.dropFirst().first)
        func height(of path: Path) -> Float {
            var low = Float.infinity
            var high = -Float.infinity
            path.forEach { element in
                switch element {
                case let .move(to: point), let .line(to: point):
                    low = min(low, point.y)
                    high = max(high, point.y)
                default:
                    break
                }
            }
            return high - low
        }
        #expect(abs(height(of: outline) - 6.5) < 0.01)
        #expect(abs(height(of: stroke) - 4) < 0.01)
    }

    @Test("Scene rotation stroke joins adjacent segments without overlap")
    func sceneRotationJoins() throws {
        let gizmo = try #require(EditorTransformGizmo(
            tool: .rotate,
            transform: Transform(position: Vector3(0, 0, 0.5)),
            parent: .identity,
            viewProjection: .identity,
            size: Size(width: 640, height: 480),
            is2D: true
        ))
        var context = UIGraphicsContext()
        gizmo.draw(in: &context, highlighted: nil, strokeAppearance: .sceneViewport)
        let stroke = try #require(context.getDrawCommands().compactMap { command -> Path? in
            if case let .drawPath(path, _, .fill(color)) = command, color == EditorTransformGizmo.Handle.z.color {
                return path
            }
            return nil
        }.first)
        var elements: [Path.Element] = []
        stroke.forEach { elements.append($0) }
        try #require(elements.count == 64 * 5)
        for index in stride(from: 0, to: elements.count, by: 5) {
            let nextIndex = (index + 5) % elements.count
            if case let .line(to: outer) = elements[index + 1], case let .move(to: nextOuter) = elements[nextIndex] {
                #expect(outer == nextOuter)
            } else {
                Issue.record("Expected joined quadrilateral stroke segments")
            }
        }
    }

    @Test("Scene rotation draws edge-on axes once and puts colors above all outlines")
    func sceneRotationLayering() throws {
        let gizmo = try #require(EditorTransformGizmo(
            tool: .rotate,
            transform: Transform(position: Vector3(0, 0, 0.5)),
            parent: .identity,
            viewProjection: .identity,
            size: Size(width: 640, height: 480),
            is2D: false
        ))
        var context = UIGraphicsContext()
        gizmo.draw(in: &context, highlighted: .x, strokeAppearance: .sceneViewport)
        let fills = context.getDrawCommands().compactMap { command -> (Path, Color)? in
            if case let .drawPath(path, _, .fill(color)) = command {
                return (path, color)
            }
            return nil
        }
        let outline = Color.black.opacity(0.75)
        #expect(fills.count == 6)
        #expect(fills.map { $0.1 } == [outline, outline, outline, EditorTransformGizmo.Handle.y.color, EditorTransformGizmo.Handle.z.color, .yellow])
        let edgeOnStroke = try #require(fills.first { $0.1 == .yellow }?.0)
        var segments = 0
        edgeOnStroke.forEach { if $0 == .closeSubpath { segments += 1 } }
        #expect(segments == 1)
    }

    @Test("disabled explicit gizmo is omitted from overlay model")
    func disabledGizmoIsOmittedFromOverlayModel() {
        let world = World(name: "EditorGizmoOverlayDisabled")
        let entity = world.spawn("Hidden") {
            Transform()
            EditorGizmo(name: "Hidden", kind: .custom, isEnabled: false)
        }

        let icons = EditorGizmoOverlayModel.icons(in: world, editorIDsByEntityID: [entity.id: "hidden"])
        #expect(icons.isEmpty)
    }

    @Test("runtime light types and explicit markers resolve to distinct symbols")
    func resolvesMarkerGlyphs() {
        let world = World(name: "EditorGizmoGlyphs")
        let sun = world.spawn("Sun") {
            Transform()
            DirectionalLightComponent()
        }
        let spotlight = world.spawn("Spot") {
            Transform()
            Light2D(spotAngle: 0.4)
        }
        let camera = world.spawn("Camera") {
            Transform()
            Camera()
        }
        let explicit = world.spawn("Custom") {
            Transform()
            Light2D(kind: .directional)
            EditorGizmo(kind: .custom, size: 2, color: .green)
        }
        let icons = EditorGizmoOverlayModel.icons(
            in: world,
            editorIDsByEntityID: [sun.id: "sun", spotlight.id: "spot", camera.id: "camera", explicit.id: "custom"]
        )
        let byID = Dictionary(uniqueKeysWithValues: icons.map { ($0.editorEntityID, $0) })
        #expect(byID["sun"]?.glyph == .directionalLight)
        #expect(byID["spot"]?.glyph == .spotLight)
        #expect(byID["camera"]?.glyph == .camera)
        #expect(byID["custom"]?.glyph == .custom)
        #expect(byID["custom"]?.color == .green)
        #expect(byID["custom"]?.sideLength == 72)
    }

    @Test("Child light icons project the propagated world position")
    func lightIconUsesWorldPosition() async {
        let world = World(name: "GizmoWorldSpace")
        world.addSystem(TransformSystem.self, on: .postUpdate)
        world.addSystem(ChildTransformSystem.self, on: .postUpdate)
        let root = Transform(position: [0, 1.5, -13.6])
        let local = Transform(position: [2, 3, 5])
        let parent = world.spawn("Courtyard") { root }
        let lamp = world.spawn("Lamp") {
            local
            PointLightComponent()
        }
        parent.addChild(lamp)
        await world.runScheduler(.postUpdate, deltaTime: 1.0 / 60)
        let icons = EditorGizmoOverlayModel.icons(in: world, editorIDsByEntityID: [lamp.id: "lamp"])
        #expect(icons.first?.position == root.position + local.position)
    }

    @Test("light entity receives default gizmo without explicit component")
    func defaultLightGizmoIsCreated() {
        let world = World(name: "EditorGizmoOverlayLight")
        let entity = world.spawn("Point Light") {
            Transform()
            Light2D()
        }

        let icons = EditorGizmoOverlayModel.icons(in: world, editorIDsByEntityID: [entity.id: "light"])
        #expect(icons.count == 1)
        #expect(icons.first?.kind == .light)
        #expect(icons.first?.glyph == .pointLight)
        #expect(icons.first?.isExplicit == false)
    }
}

private let sceneYAML = """
    format: ada.scene
    schemaVersion: 1
    scene:
      id: test-scene
      name: Test
    entities:
      - id: root
        name: Root
        enabled: true
        parent:
        components:
          AdaTransform.Transform:
            position: [0, 0, 0]
            rotation: [0, 0, 0, 1]
            scale: [1, 1, 1]
      - id: light
        name: Light
        enabled: true
        parent:
        components:
          AdaTransform.Transform:
            position: [10, 20, 0]
            rotation: [0, 0, 0, 1]
            scale: [1, 1, 1]
          Example.UnknownComponent:
            value: 42
    """

private let sceneYAMLWithGizmo = """
    format: ada.scene
    schemaVersion: 1
    scene:
      id: test-scene
      name: Test
    entities:
      - id: root
        name: Root
        enabled: true
        parent:
        components:
          AdaTransform.Transform:
            position: [0, 0, 0]
            rotation: [0, 0, 0, 1]
            scale: [1, 1, 1]
          AdaScene.EditorGizmo:
            name: Root Gizmo
            kind: custom
            isEnabled: true
            size: 1
    """
