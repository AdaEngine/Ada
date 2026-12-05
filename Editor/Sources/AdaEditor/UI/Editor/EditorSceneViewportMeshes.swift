@_spi(AdaEngine) import AdaEngine
import Foundation
import Math
import Observation

@MainActor
@Observable
final class EditorMeshEditing {
    enum Tool: Equatable { case place, paint, erase, selectInstance }
    enum Placement: String, CaseIterable {
        case individual = "Individual"
        case instances = "Instances"
    }

    struct Group: Identifiable {
        let id: String
        let name: String
        let reference: String
        let placements: [SceneMeshPlacement]

        init?(entity: EditorSceneEntity) {
            guard let payload = entity.components[EditorBuiltInComponentType.model3DSource],
                  let source = payload["source"]?.stringValue, let value = payload["meshPlacements"],
                  let data = try? value.encoded(),
                  let placements = try? JSONDecoder().decode([SceneMeshPlacement].self, from: data) else {
                      return nil
                  }
            id = entity.id
            name = entity.name
            reference = source
            self.placements = placements
        }
    }

    @MainActor
    final class Stroke {
        let tool: Tool
        let content: String
        let group: Group?
        let groupMatrix: Transform3D
        var lastScreenPoint: Point
        var locations: [Vector3] = []
        var removed: Set<UInt64> = []

        init(tool: Tool, content: String, group: Group?, groupMatrix: Transform3D, at point: Point) {
            self.tool = tool
            self.content = content
            self.group = group
            self.groupMatrix = groupMatrix
            lastScreenPoint = point
        }
    }

    var isEnabled = false
    var placement: Placement = .individual
    var tool: Tool?
    var reference = ""
    var preparedModel: (bounds: AABB, maximumPlacements: Int)?
    var status: String?
    var error: String?
    var selectedInstanceID: UInt64?
    var groupID: String? {
        didSet {
            if groupID != oldValue { selectedInstanceID = nil }
        }
    }

    private(set) var groups: [Group] = []
    @ObservationIgnored var validationTask: Task<Void, Never>?
    @ObservationIgnored var stroke: Stroke?
    @ObservationIgnored var hover: Vector3?
    @ObservationIgnored var touchContact: RID?

    var groupsForAsset: [Group] { groups.filter { $0.reference == reference } }
    var group: Group? { groupsForAsset.first { $0.id == groupID } }
    var modelBounds: AABB? { preparedModel?.bounds }

    var selectedInstance: SceneMeshPlacement? {
        group?.placements.first { $0.id == selectedInstanceID }
    }

    func sync(_ model: EditorSceneModel?) {
        groups = model?.entities.compactMap(Group.init(entity:)) ?? []
        if group == nil {
            groupID = nil
        } else if selectedInstance == nil {
            selectedInstanceID = nil
        }
    }

    func cancelGesture() {
        stroke = nil
        hover = nil
        touchContact = nil
    }

    func close() {
        cancelGesture()
        tool = nil
        isEnabled = false
    }

    func resetAsset() {
        validationTask?.cancel()
        validationTask = nil
        reference = ""
        groupID = nil
        preparedModel = nil
        status = nil
        error = nil
    }

    func chooseTool(_ choice: Tool) {
        cancelGesture()
        if tool == choice {
            tool = nil
            return
        }
        if choice != .place { placement = .instances }
        tool = choice
    }
}

extension EditorSceneViewportModel {
    func setMeshEditing(_ enabled: Bool) {
        guard enabled != meshEditing.isEnabled else {
            return
        }
        if enabled {
            endTransformDrag(cancelled: true)
            setTerrainEditing(false)
            decalEditing.setEnabled(false)
            setAnnotationMode(false)
            meshEditing.isEnabled = true
            setDisplayMode(.threeD)
        } else {
            meshEditing.close()
        }
    }

    func selectMeshAsset(_ reference: String) {
        let editing = meshEditing
        editing.cancelGesture()
        editing.resetAsset()
        guard !reference.isEmpty else {
            return
        }
        editing.reference = reference
        editing.status = "Checking GLB model…"
        let source = sceneSourceURL
        let root = sceneResourceRootURL
        editing.validationTask = Task { [weak editing] in
            do {
                let prepared = try await Self.prepareMeshAsset(reference, source: source, root: root)
                guard !Task.isCancelled, let editing else {
                    return
                }
                editing.preparedModel = prepared
                editing.status = nil
            } catch {
                guard !Task.isCancelled, let editing else {
                    return
                }
                editing.status = nil
                editing.error = error is MeshPlacementError ? "The model has no static geometry" : "Unable to open the GLB model"
            }
        }
    }

    func handleMeshPointer(at point: Point, began: Bool = false, ended: Bool = false, cancelled: Bool = false) -> Bool {
        let editing = meshEditing
        guard editing.isEnabled, let tool = editing.tool, displayMode == .threeD,
              point.x.isFinite, point.y.isFinite else {
                  return false
              }
        if cancelled {
            editing.cancelGesture()
            return true
        }
        if tool == .selectInstance {
            return handleMeshInstanceSelection(at: point, ended: ended)
        }
        guard editing.modelBounds != nil else {
            return false
        }
        if tool == .place {
            editing.hover = meshPlacementPoint(at: point, allowsGrid: true)
            if began { editing.stroke = .init(tool: tool, content: sceneContent, group: editing.group, groupMatrix: .identity, at: point) }
            if ended, let stroke = editing.stroke {
                editing.stroke = nil
                if let position = editing.hover, stroke.content == sceneContent { placeMesh(at: position) }
            }
            return true
        }

        if began {
            let group = editing.group
            let matrix = group.flatMap { meshGroupMatrix(for: $0.id) } ?? .identity
            editing.stroke = .init(tool: tool, content: sceneContent, group: group, groupMatrix: matrix, at: point)
        }
        guard let stroke = editing.stroke else {
            editing.hover = meshPlacementPoint(at: point, allowsGrid: false)
            return true
        }
        sampleMeshBrush(stroke, at: point)
        if ended {
            editing.stroke = nil
            guard stroke.content == sceneContent else {
                return true
            }
            finishMeshBrush(stroke)
        }
        return true
    }

    func handleMeshTouch(_ event: TouchEvent) -> Bool {
        guard meshEditing.isEnabled, meshEditing.tool != nil else {
            return false
        }
        if event.phase == .began {
            guard meshEditing.touchContact == nil else {
                return true
            }
            meshEditing.touchContact = event.contactID
        } else if meshEditing.touchContact != event.contactID {
            return false
        }
        let handled = handleMeshPointer(
            at: event.location,
            began: event.phase == .began,
            ended: event.phase == .ended,
            cancelled: event.phase == .cancelled
        )
        if !handled || event.phase == .ended || event.phase == .cancelled { meshEditing.touchContact = nil }
        return handled
    }

    func cancelMeshPlacement() -> Bool {
        guard meshEditing.isEnabled, meshEditing.tool != nil else {
            return false
        }
        meshEditing.cancelGesture()
        meshEditing.tool = nil
        return true
    }

    func changeSelectedMeshTransform(_ update: (inout Transform) -> Void) {
        guard let group = meshEditing.group, let selected = meshEditing.selectedInstance,
              let index = group.placements.firstIndex(where: { $0.id == selected.id }) else {
                  return
              }
        var placements = group.placements
        var transform = selected.transform
        update(&transform)
        guard (try? ScalarSolid.validateTransform(transform.matrix)) != nil else {
            meshEditing.error = "Unable to update mesh placements"
            return
        }
        placements[index] = SceneMeshPlacement(id: selected.id, transform: transform)
        writeMeshPlacements(placements, group: group)
    }

    func removeSelectedMeshInstance() {
        guard let group = meshEditing.group, let selectedID = meshEditing.selectedInstanceID else {
            return
        }
        writeMeshPlacements(group.placements.filter { $0.id != selectedID }, group: group)
    }

    private func placeMesh(at position: Vector3) {
        if meshEditing.placement == .individual {
            guard var model = sceneModel else {
                return
            }
            let name = Self.placementName(meshEditing.reference)
            let entity = model.addEntity(name: name, parentID: nil)
            guard let index = model.entities.firstIndex(where: { $0.id == entity.id }) else {
                return
            }
            let positionValue = EditorSceneValue.array([position.x, position.y, position.z].map { .double(Double($0)) })
            let transform = EditorBuiltInComponentType.transform
            model.entities[index].components[transform]?["position"] = positionValue
            model.entities[index].components[EditorBuiltInComponentType.model3DSource] = ["source": .string(meshEditing.reference)]
            _ = commitMeshes(model)
        } else {
            addMeshPositions([position], to: meshEditing.group)
        }
    }

    private func handleMeshInstanceSelection(at point: Point, ended: Bool) -> Bool {
        guard let group = meshEditing.group else {
            return false
        }
        guard ended else {
            return true
        }
        let entity = runtimeEntity(for: group.id)
        let ray = meshPlacementRay(at: point)
        meshEditing.selectedInstanceID = ray.flatMap { ray in
            entity.flatMap { EditorMeshPicking.instanceHit(ray: ray, owner: $0) }
        }
        if selectedEditorID != group.id { onSelectEntity?(group.id) }
        return true
    }

    private func sampleMeshBrush(_ stroke: EditorMeshEditing.Stroke, at point: Point) {
        let delta = point - stroke.lastScreenPoint
        // Interpolate pointer updates but skip misses and preserve the last accepted world-space spacing.
        let samples = max(1, Int(min(8, (delta.squaredLength.squareRoot() / 16).rounded(.up))))
        for step in 1...samples {
            let sample = stroke.lastScreenPoint + delta * (Float(step) / Float(samples))
            guard let position = meshPlacementPoint(at: sample, allowsGrid: false) else {
                if step == samples { meshEditing.hover = nil }
                continue
            }
            if step == samples { meshEditing.hover = position }
            switch stroke.tool {
            case .paint:
                if stroke.locations.last.map({ ($0 - position).squaredLength >= 0.36 }) ?? true {
                    stroke.locations.append(position)
                }
            case .erase:
                for placement in stroke.group?.placements ?? [] where !stroke.removed.contains(placement.id) {
                    let center = (stroke.groupMatrix * Vector4(placement.transform.position, 1)).xyz
                    if (center - position).squaredLength < 0.64 { stroke.removed.insert(placement.id) }
                }
            default:
                break
            }
        }
        stroke.lastScreenPoint = point
    }

    private func finishMeshBrush(_ stroke: EditorMeshEditing.Stroke) {
        switch stroke.tool {
        case .paint where !stroke.locations.isEmpty:
            addMeshPositions(stroke.locations, to: stroke.group)
        case .erase where !stroke.removed.isEmpty:
            if let group = stroke.group {
                writeMeshPlacements(group.placements.filter { !stroke.removed.contains($0.id) }, group: group)
            }
        default:
            break
        }
    }

    private func addMeshPositions(_ positions: [Vector3], to group: EditorMeshEditing.Group?) {
        let matrix = group.flatMap { meshGroupMatrix(for: $0.id) } ?? .identity
        guard let maximum = meshEditing.preparedModel?.maximumPlacements,
              positions.count <= maximum - (group?.placements.count ?? 0),
              (try? ScalarSolid.validateTransform(matrix)) != nil else {
            meshEditing.error = "Unable to update mesh placements"
            return
        }
        let inverse = matrix.inverse
        var placements = group?.placements ?? []
        var reserved = Set(placements.map(\.id))
        for position in positions {
            var id = UInt64.random(in: 1...UInt64(Int64.max))
            while !reserved.insert(id).inserted { id = UInt64.random(in: 1...UInt64(Int64.max)) }
            let local = (inverse * Vector4(position, 1)).xyz
            placements.append(SceneMeshPlacement(id: id, transform: Transform(position: local)))
        }
        writeMeshPlacements(placements, group: group)
    }

    private func writeMeshPlacements(_ placements: [SceneMeshPlacement], group: EditorMeshEditing.Group?) {
        guard var model = sceneModel, !meshEditing.reference.isEmpty else {
            return
        }
        guard let maximum = meshEditing.preparedModel?.maximumPlacements, placements.count <= maximum else {
            meshEditing.error = "Unable to update mesh placements"
            return
        }
        do {
            let value = try EditorSceneValue.decode(JSONEncoder().encode(placements))
            let id: String
            if let group {
                id = group.id
                model.selectEntity(id)
            } else {
                let baseName = Self.placementName(meshEditing.reference) + " " + L10n.tr("Instances")
                let number = meshEditing.groupsForAsset.count + 1
                let name = number == 1 ? baseName : "\(baseName) \(number)"
                id = model.addEntity(name: name, parentID: nil).id
            }
            guard let index = model.entities.firstIndex(where: { $0.id == id }) else {
                return
            }
            let key = EditorBuiltInComponentType.model3DSource
            var payload = model.entities[index].components[key] ?? ["source": .string(meshEditing.reference)]
            payload["meshPlacements"] = value
            model.entities[index].components[key] = payload
            if commitMeshes(model) {
                meshEditing.groupID = id
            }
        } catch {
            meshEditing.error = "Unable to update mesh placements"
        }
    }

    private func commitMeshes(_ model: EditorSceneModel) -> Bool {
        guard let previous = sceneModel, model != previous else {
            return false
        }
        do {
            let content = try model.encodedYAML(updatingEntitiesFrom: previous, in: sceneContent)
            sceneContent = content
            sceneModel = model
            selectedEditorID = model.editor?.selectedEntity
            if liveSceneEdits.isReady {
                liveSceneEdits.submit(model, in: self)
            } else {
                _ = reloadSceneRuntimeIfReady()
            }
            onDocumentContentChanged?(content)
            onSelectionChanged?(selectedEntityViewModel(editorID: selectedEditorID, model: model))
            meshEditing.error = nil
            return true
        } catch {
            meshEditing.error = "Unable to update mesh placements"
            return false
        }
    }

    private func meshPlacementRay(at screenPoint: Point) -> Ray? {
        guard screenPoint.x.isFinite, screenPoint.y.isFinite else {
            return nil
        }
        let state = cameraState(for: viewportSize)
        return EditorPicking.ray(
            point: screenPoint,
            viewportSize: viewportSize,
            cameraTransform: state.transform.matrix,
            projection: state.projection.makeClipView()
        )
    }

    private func meshPlacementPoint(at screenPoint: Point, allowsGrid: Bool) -> Vector3? {
        guard let ray = meshPlacementRay(at: screenPoint) else {
            return nil
        }
        if let world, let point = EditorMeshPicking.staticSurface(ray: ray, world: world) {
            return point
        }
        guard allowsGrid, abs(ray.direction.y) > 0.0001 else {
            return nil
        }
        let distance = -ray.origin.y / ray.direction.y
        return distance.isFinite && distance >= 0 ? ray.origin + ray.direction * distance : nil
    }

    func drawMeshPlacementGuide(in context: inout UIGraphicsContext, viewProjection: Transform3D, size: Size, theme: Theme) {
        guard meshEditing.isEnabled, displayMode == .threeD else {
            return
        }
        let hover = meshEditing.hover.flatMap { project($0, viewProjection: viewProjection, size: size) }
        if let hover { drawViewportMarker(at: hover, radius: 7, color: theme.editorColors.blue, in: &context) }
        if let stroke = meshEditing.stroke, stroke.tool == .paint {
            for position in stroke.locations.suffix(24) {
                if let point = project(position, viewProjection: viewProjection, size: size) {
                    drawViewportMarker(at: point, radius: 4, color: theme.editorColors.blue, in: &context)
                }
            }
        }
        guard let bounds = meshEditing.modelBounds else {
            return
        }
        if meshEditing.tool == .place, let position = meshEditing.hover {
            drawMeshBounds(bounds, matrix: Transform(position: position).matrix, in: &context, projection: viewProjection, size: size, color: theme.editorColors.blue)
        }
        if let group = meshEditing.group, let selected = meshEditing.selectedInstance, let matrix = meshGroupMatrix(for: group.id) {
            drawMeshBounds(bounds, matrix: matrix * selected.transform.matrix, in: &context, projection: viewProjection, size: size, color: theme.editorColors.purple)
        }
    }

    private func drawMeshBounds(
        _ bounds: AABB, matrix: Transform3D, in context: inout UIGraphicsContext, projection: Transform3D, size: Size, color: Color
    ) {
        let points = (0..<8).map { corner -> Vector2? in
            let position = Vector3(
                corner & 1 == 0 ? bounds.min.x : bounds.max.x,
                corner & 2 == 0 ? bounds.min.y : bounds.max.y,
                corner & 4 == 0 ? bounds.min.z : bounds.max.z
            )
            return project((matrix * Vector4(position, 1)).xyz, viewProjection: projection, size: size)
        }
        for start in points.indices {
            for mask in [1, 2, 4] where start & mask == 0 {
                guard let a = points[start], let b = points[start | mask] else {
                    continue
                }
                context.drawLine(start: a, end: b, lineWidth: 1.5, color: color)
            }
        }
    }

    private func meshGroupMatrix(for id: String) -> Transform3D? {
        if let entity = runtimeEntity(for: id), let matrix = EditorPicking.worldMatrix(for: entity) {
            return matrix
        }
        guard let model = sceneModel else {
            return nil
        }
        var matrix = Transform3D.identity
        var current: String? = id
        var visited: Set<String> = []
        while let id = current, visited.insert(id).inserted,
              let entity = model.entities.first(where: { $0.id == id }),
              let payload = entity.components[EditorBuiltInComponentType.transform],
              let transform = try? EditorComponentPayloadDecoder.decode(Transform.self, payload: payload) as? Transform {
            matrix = transform.matrix * matrix
            current = entity.parent
        }
        return matrix
    }

    nonisolated private static func placementName(_ reference: String) -> String {
        URL(fileURLWithPath: reference).deletingPathExtension().lastPathComponent
    }

    @concurrent nonisolated private static func prepareMeshAsset(
        _ reference: String, source: URL?, root: URL?
    ) async throws -> (bounds: AABB, maximumPlacements: Int) {
        let url = try EditorModelResource.resolve(reference, sourceURL: source, resourceRootURL: root)
        guard url.pathExtension.lowercased() == "glb" else {
            throw MeshPlacementError.unsupportedModel
        }
        let resourceRoot = root ?? url.deletingLastPathComponent()
        let loader = NativeGLTFLoader(resourceRoot: resourceRoot, maximumTotalBytes: ModelImportLimits().maximumEncodedBytes)
        let model = try await loader.load(url: url)
        return try staticMeshBounds(model)
    }

    nonisolated private static func staticMeshBounds(_ model: GLTFImportResult) throws -> (bounds: AABB, maximumPlacements: Int) {
        let sceneIndex = model.defaultScene ?? 0
        guard model.scenes.indices.contains(sceneIndex), model.animations.isEmpty,
              model.nodes.count <= TerrainMeshPrototype.maximumNodes, model.materials.count <= 256 else {
            throw MeshPlacementError.unsupportedModel
        }
        try model.validateGeometry()
        var pending = model.scenes[sceneIndex].map { ($0, Transform3D.identity) }
        var visited: Set<Int> = []
        var drawParts = 0
        var lower = Vector3(.greatestFiniteMagnitude)
        var upper = -lower
        var hasGeometry = false
        while let (index, parent) = pending.popLast() {
            try Task.checkCancellation()
            guard model.nodes.indices.contains(index), visited.insert(index).inserted else {
                throw MeshPlacementError.unsupportedModel
            }
            let node = model.nodes[index]
            let matrix = parent * (node.restPose?.matrix ?? node.transform)
            let determinant = matrix.determinant
            guard node.skinIndex == nil, node.weights?.isEmpty != false, determinant.isFinite, determinant != 0 else {
                throw MeshPlacementError.unsupportedModel
            }
            pending.append(contentsOf: node.children.map { ($0, matrix) })
            guard let index = node.meshIndex else {
                continue
            }
            guard model.meshes.indices.contains(index) else {
                throw MeshPlacementError.unsupportedModel
            }
            let mesh = model.meshes[index]
            guard mesh.morphTargetCount == 0 else {
                throw MeshPlacementError.unsupportedModel
            }
            for part in mesh.primitives {
                drawParts += 1
                guard drawParts <= TerrainMeshPrototype.maximumDrawParts, part.mode == .triangles || part.mode == .triangleFan else {
                    throw MeshPlacementError.unsupportedModel
                }
                guard let accessor = part.attributes[.position], (part.indices?.count ?? accessor.count) >= 3 else {
                    continue
                }
                let values = accessor.values
                for index in stride(from: 0, to: values.count, by: 3) {
                    let point = (matrix * Vector4(values[index], values[index + 1], values[index + 2], 1)).xyz
                    guard point.x.isFinite, point.y.isFinite, point.z.isFinite else {
                        throw MeshPlacementError.unsupportedModel
                    }
                    lower = Vector3(min(lower.x, point.x), min(lower.y, point.y), min(lower.z, point.z))
                    upper = Vector3(max(upper.x, point.x), max(upper.y, point.y), max(upper.z, point.z))
                    hasGeometry = true
                }
            }
        }
        guard hasGeometry else {
            throw MeshPlacementError.unsupportedModel
        }
        let maximum = min(TerrainMeshPrototype.maximumPlacementsPerCell, TerrainMeshPrototype.maximumDrawInstancesPerCell / max(1, drawParts))
        return (AABB(min: lower, max: upper), maximum)
    }
}

private enum MeshPlacementError: Error { case unsupportedModel }
