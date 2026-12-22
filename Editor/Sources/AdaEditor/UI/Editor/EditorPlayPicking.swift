import AdaAssets
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaRender
@_spi(Internal) import AdaUI
import Math

/// Read-only input and selection geometry for the frame displayed by a player.
@MainActor
final class EditorPlayPicking {
    enum Mode: Equatable { case twoD, threeD }
    enum Hit: Equatable { case outside, scene(Entity.ID?) }

    struct IndicatorLine {
        let start: Vector2
        let end: Vector2
        let axis: Int?
    }

    private struct CameraFrame {
        let camera: SpritePickingCamera
        var compositesOnExistingColor = false
        var tests3DDrawableDepth = false
    }

    private struct Frame {
        let cameras: [CameraFrame]
        let imageSize: Size
        let mode: Mode
        let drawables: [Drawable]
    }

    private struct Drawable {
        enum Geometry {
            case sprite(Sprite)
            case mesh2D(Mesh, sortKey: Float)
            case mesh3D(Mesh, skin: [Transform3D])
            case instances(Mesh, [Mesh3DInstance])
            case terrain(Terrain3D)
            case terrainQueries(TerrainSurfaceQueries)
        }

        let id: Entity.ID
        let matrix: Transform3D
        let geometry: Geometry

        var mode: Mode {
            switch geometry {
            case .sprite, .mesh2D: .twoD
            case .mesh3D, .instances, .terrain, .terrainQueries: .threeD
            }
        }

        var painterKey: Float {
            if case let .mesh2D(_, sortKey) = geometry {
                return sortKey
            }
            return matrix.origin.z
        }
    }

    private var frame: Frame?
    private var lastPick: (entity: Entity.ID, camera: Entity.ID)?
    private var sessionGeneration: UInt64 = 0
    private(set) var frameRevision: UInt64 = 0

    func reset() {
        sessionGeneration &+= 1
        lastPick = nil
        present(nil)
    }

    func prepareFrame(world: World, texture: Texture2D, mode: Mode?, metrics: PlaytestRenderMetrics) -> @MainActor () -> Void {
        let prepared = makeFrame(world: world, texture: texture, mode: mode)
        let generation = sessionGeneration
        return { [weak self] in
            guard let self, self.sessionGeneration == generation else {
                return
            }
            guard let prepared, let cameraOrder = metrics.renderedCameraOrder(for: texture) else {
                self.present(nil)
                return
            }
            self.present(self.orderCameras(in: prepared, using: cameraOrder))
        }
    }

    private func orderCameras(in frame: Frame, using ids: [Entity.ID]) -> Frame {
        let cameras = ids.compactMap { id in frame.cameras.first { $0.camera.entityID == id } }
        return Frame(cameras: cameras, imageSize: frame.imageSize, mode: frame.mode, drawables: frame.drawables)
    }

    private func makeFrame(world: World, texture: Texture2D, mode: Mode?) -> Frame? {
        guard let mode, let texture = texture as? RenderTexture else {
            return nil
        }
        let entities = world.getEntities()
        let cameras = entities.compactMap { entity -> CameraFrame? in
            guard entity.isActive, let camera = entity.components[Camera.self], camera.isActive,
                  case let .texture(handle) = camera.renderTarget, handle.asset === texture
            else { return nil }
            return CameraFrame(
                camera: SpritePickingCamera(
                    entityID: entity.id,
                    viewport: camera.pixelPerfectPresentation ?? camera.logicalViewport.rect,
                    projection: camera.computedData.projectionMatrix,
                    worldTransform: camera.viewMatrix.inverse,
                    renderOrder: camera.renderOrder
                ),
                compositesOnExistingColor: camera.clearFlags.contains(.loadExistingColor),
                tests3DDrawableDepth: entity.components[CameraRenderGraph.self]?.subgraphLabel == .main3D
            )
        }
        let scale = texture.scaleFactor > 0 ? texture.scaleFactor : 1
        return captureFrame(
            entities: entities,
            cameras: cameras,
            imageSize: Size(width: Float(texture.width) / scale, height: Float(texture.height) / scale),
            mode: mode
        )
    }

    func capture(world: World, cameras: [SpritePickingCamera], imageSize: Size, mode: Mode, renderedCameraIDs: [Entity.ID]? = nil) {
        let frame = captureFrame(entities: world.getEntities(), cameras: cameras.map { CameraFrame(camera: $0) }, imageSize: imageSize, mode: mode)
        present(renderedCameraIDs.map { orderCameras(in: frame, using: $0) } ?? frame)
    }

    private func present(_ next: Frame?) {
        if next != nil || frame != nil {
            frame = next
            frameRevision &+= 1
        }
    }

    private func captureFrame(entities: [Entity], cameras: [CameraFrame], imageSize: Size, mode: Mode) -> Frame {
        let includes3D = mode == .threeD || cameras.contains(where: \.tests3DDrawableDepth)
        var drawables: [Drawable] = []
        for entity in entities {
            let sprite = mode == .twoD ? entity.components[Sprite.self] : nil
            let mesh = mode == .twoD ? entity.components[Mesh2D.self]?.mesh : nil
            let geometry = includes3D ? geometry3D(of: entity) : nil
            guard sprite != nil || mesh != nil || geometry != nil,
                  let visibleMatrix = EditorPicking.worldMatrix(for: entity, requiringVisible: true)
            else { continue }
            let matrix = entity.components[GlobalTransform.self]?.matrix ?? visibleMatrix
            if let sprite {
                drawables.append(Drawable(id: entity.id, matrix: matrix, geometry: .sprite(sprite)))
            }
            if let mesh {
                let sortKey = entity.components[Transform.self]?.position.z ?? matrix.origin.z
                drawables.append(Drawable(id: entity.id, matrix: matrix, geometry: .mesh2D(mesh, sortKey: sortKey)))
            }
            if let geometry {
                drawables.append(Drawable(id: entity.id, matrix: matrix, geometry: geometry))
            }
        }
        return Frame(cameras: cameras, imageSize: imageSize, mode: mode, drawables: drawables)
    }

    private func geometry3D(of entity: Entity) -> Drawable.Geometry? {
        if let mesh = entity.components[Mesh3DComponent.self]?.mesh {
            return .mesh3D(mesh, skin: entity.components[SkinnedMesh3DComponent.self]?.matrices ?? [])
        }
        if let batch = entity.components[Mesh3DInstancesComponent.self] {
            return .instances(batch.mesh, batch.instances)
        }
        if let terrain = entity.components[Terrain3D.self] {
            return .terrain(terrain)
        }
        if let surface = entity.components[MeshTerrain3DSourceSurface.self]?.queries ?? entity.components[Terrain3DSourceSurface.self]?.queries {
            return .terrainQueries(surface)
        }
        return nil
    }

    func pick(at point: Point, in size: Size, mode: Mode) -> Hit {
        guard let frame, frame.mode == mode, let imageScale = Self.scale(from: size, to: frame.imageSize) else {
            return .outside
        }
        let imagePoint = point * imageScale
        var clickedPicture = false
        for view in frame.cameras.reversed() {
            guard let segment = view.camera.ray(at: imagePoint) else { continue }
            clickedPicture = true
            let selected: Entity.ID?
            if mode == .twoD {
                selected = pick2D(frame.drawables, segment: segment, view: view)
            } else {
                selected = pick3D(frame.drawables, segment: segment)?.id
            }
            if let selected {
                lastPick = (selected, view.camera.entityID)
                return .scene(selected)
            }
            if !view.compositesOnExistingColor { break }
        }
        if clickedPicture { lastPick = nil }
        return clickedPicture ? .scene(nil) : .outside
    }

    private func pick2D(_ drawables: [Drawable], segment: SpritePickingRay, view: CameraFrame) -> Entity.ID? {
        let nearestDepth = view.tests3DDrawableDepth ? pick3D(drawables, segment: segment)?.distance : nil
        let maximumDistance = nearestDepth ?? segment.maximumDistance
        var best: Drawable?
        for drawable in drawables where drawable.mode == .twoD {
            if let best {
                let depth = drawable.painterKey
                let currentDepth = best.painterKey
                if depth < currentDepth || (depth == currentDepth && drawable.id < best.id) { continue }
            }
            switch drawable.geometry {
            case let .sprite(sprite):
                let candidate = SpritePickingCandidate(entityID: drawable.id, sprite: sprite, worldTransform: drawable.matrix)
                guard SpritePicker.hitTest(candidate, ray: segment.ray, maximumDistance: maximumDistance, cameraID: view.camera.entityID) != nil
                else { continue }
            case let .mesh2D(mesh, _):
                guard EditorMeshPicking.renderedMeshDistance(ray: segment.ray, mesh: mesh, matrix: drawable.matrix, maximum: maximumDistance) != nil
                else { continue }
            default:
                continue
            }
            best = drawable
        }
        return best?.id
    }

    private func pick3D(_ drawables: [Drawable], segment: SpritePickingRay) -> (id: Entity.ID, distance: Float)? {
        var nearest = segment.maximumDistance
        var result: Entity.ID?
        for drawable in drawables where drawable.mode == .threeD {
            let ray = segment.ray
            let distance: Float?
            switch drawable.geometry {
            case let .mesh3D(mesh, skin):
                distance = EditorMeshPicking.renderedMeshDistance(ray: ray, mesh: mesh, matrix: drawable.matrix, skin: skin, maximum: nearest)
            case let .instances(mesh, instances):
                distance = instanceDistance(ray: ray, mesh: mesh, instances: instances, matrix: drawable.matrix, maximum: nearest)
            case let .terrain(terrain):
                distance = EditorPicking.localRay(ray, matrix: drawable.matrix).flatMap { EditorTerrainBrush.hit(ray: $0, terrain: terrain)?.distance }
            case let .terrainQueries(queries):
                distance = EditorPicking.localRay(ray, matrix: drawable.matrix).flatMap { EditorMeshPicking.terrainDistance(ray: $0, queries: queries) }
            case .sprite, .mesh2D:
                continue
            }
            if let distance, distance < nearest {
                nearest = distance
                result = drawable.id
            }
        }
        return result.map { ($0, nearest) }
    }

    private func instanceDistance(ray: Ray, mesh: Mesh, instances: [Mesh3DInstance], matrix: Transform3D, maximum: Float) -> Float? {
        var nearest: Float?
        for instance in instances {
            if let distance = EditorMeshPicking.renderedMeshDistance(ray: ray, mesh: mesh, matrix: matrix * instance.transform, maximum: nearest ?? maximum) {
                nearest = distance
            }
        }
        return nearest
    }

    func indicator(for selectedID: Entity.ID, in size: Size, mode: Mode) -> [IndicatorLine] {
        guard let frame, frame.mode == mode, let viewScale = Self.scale(from: frame.imageSize, to: size),
              let drawable = frame.drawables.first(where: { $0.id == selectedID && $0.mode == mode })
        else { return [] }

        let originatingCamera = lastPick.flatMap { pick in
            pick.entity == selectedID && frame.cameras.contains { $0.camera.entityID == pick.camera } ? pick.camera : nil
        }
        for view in frame.cameras.reversed() where originatingCamera == nil || view.camera.entityID == originatingCamera {
            let camera = view.camera
            let cameraMatrix = camera.projection * camera.worldTransform.inverse
            let project: (Vector3) -> Vector2? = { position in
                EditorTransformGizmo.project(position, matrix: cameraMatrix, size: camera.viewport.size).flatMap { projected in
                    let point = projected + camera.viewport.origin
                    return camera.viewport.contains(point: point) ? point * viewScale : nil
                }
            }
            switch mode {
            case .twoD:
                let lines = outline(for: drawable, project: project)
                if !lines.isEmpty {
                    return lines
                }
            case .threeD:
                if let center = project(drawable.matrix.origin) {
                    return axes(at: center, matrix: drawable.matrix, project: project)
                }
            }
        }
        return []
    }

    private func outline(for drawable: Drawable, project: (Vector3) -> Vector2?) -> [IndicatorLine] {
        let min: Vector2
        let max: Vector2
        switch drawable.geometry {
        case let .sprite(sprite):
            let size = (sprite.size ?? sprite.texture?.asset.size.toSize() ?? Size(width: 1, height: 1)).asVector2
            min = Vector2(-0.5 - sprite.anchor.x, -0.5 - sprite.anchor.y) * size
            max = min + size
        case let .mesh2D(mesh, _):
            min = mesh.bounds.min.xy
            max = mesh.bounds.max.xy
        default:
            return []
        }
        let corners = [
            Vector2(min.x, min.y), Vector2(max.x, min.y),
            Vector2(max.x, max.y), Vector2(min.x, max.y)
        ].map { point in project((drawable.matrix * Vector4(point.x, point.y, 0, 1)).xyz) }
        return corners.indices.compactMap { index in
            guard let start = corners[index], let end = corners[(index + 1) % corners.count] else {
                return nil
            }
            return IndicatorLine(start: start, end: end, axis: nil)
        }
    }

    private func axes(at center: Vector2, matrix: Transform3D, project: (Vector3) -> Vector2?) -> [IndicatorLine] {
        let axes = [matrix.x.xyz, matrix.y.xyz, matrix.z.xyz]
        return axes.enumerated().compactMap { index, vector in
            guard vector.squaredLength > 0, let point = project(matrix.origin + vector.normalized * 0.5) else {
                return nil
            }
            let direction = point - center
            guard direction.squaredLength > 0.25 else {
                return nil
            }
            return IndicatorLine(start: center, end: center + direction.normalized * 30, axis: index)
        }
    }

    private static func scale(from source: Size, to destination: Size) -> Vector2? {
        guard source.width.isFinite, source.height.isFinite, source.width > 0, source.height > 0,
              destination.width.isFinite, destination.height.isFinite, destination.width > 0, destination.height > 0
        else { return nil }
        return destination.asVector2 / source.asVector2
    }
}

/// Player-only host layer. It does not enter the game world or its render target.
struct EditorPlayPickingLayer: View {
    let picking: EditorPlayPicking
    let mode: EditorPlayPicking.Mode
    let selectedID: Entity.ID?
    let showsIndicator: Bool
    let onSelection: (Entity.ID?) -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                EditorPlayPickingInput(mode: mode) { point in
                    if case let .scene(id) = picking.pick(at: point, in: geometry.size, mode: mode) {
                        onSelection(id)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .accessibilityIdentifier("AdaEditor.GameWindow.PickingSurface")
                if showsIndicator, let selectedID {
                    Canvas(drawingRevision: { picking.frameRevision }) { context, size in
                        for line in picking.indicator(for: selectedID, in: size, mode: mode) {
                            let start = line.start
                            let end = line.end
                            let direction = end - start
                            guard direction.squaredLength > 0 else { continue }
                            let normal = Vector2(-direction.y, direction.x).normalized
                            context.fill(stroke(from: start, to: end, offset: normal * 3.25), with: theme.editorColors.surfaceElevated)
                            context.fill(stroke(from: start, to: end, offset: normal * 2), with: axisColor(line.axis))
                        }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .mask(RectangleShape())
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("AdaEditor.GameWindow.SelectionIndicator")
                }
            }
        }
    }

    private func stroke(from start: Vector2, to end: Vector2, offset: Vector2) -> Path {
        Path { path in
            path.move(to: start + offset)
            path.addLine(to: end + offset)
            path.addLine(to: end - offset)
            path.addLine(to: start - offset)
            path.closeSubpath()
        }
    }

    private func axisColor(_ axis: Int?) -> Color {
        switch axis {
        case 0: theme.editorColors.controlDestructive
        case 1: theme.editorColors.controlPositive
        default: theme.editorColors.controlInfo
        }
    }
}

private struct EditorPlayPickingInput: UIViewRepresentable {
    let mode: EditorPlayPicking.Mode
    let onSelection: (Point) -> Void

    func makeUIView(in _: Context) -> EditorPlayPickingInputView {
        let view = EditorPlayPickingInputView(frame: .zero)
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: EditorPlayPickingInputView, in _: Context) {
        view.mode = mode
        view.onSelection = onSelection
    }
}

private final class EditorPlayPickingInputView: UIView {
    var mode: EditorPlayPicking.Mode? {
        didSet {
            if oldValue != mode { clickOrigin = nil }
        }
    }

    var onSelection: ((Point) -> Void)?
    private var clickOrigin: Point?

    override func onMouseEvent(_ event: MouseEvent) {
        if event.phase == .cancelled {
            clickOrigin = nil
            return
        }
        guard event.button == .left else {
            return
        }
        switch event.phase {
        case .began:
            clickOrigin = event.mousePosition
        case .ended:
            defer { clickOrigin = nil }
            guard let clickOrigin, (event.mousePosition - clickOrigin).squaredLength <= 16,
                  bounds.contains(point: event.mousePosition)
            else { return }
            onSelection?(event.mousePosition)
        default:
            break
        }
    }
}
