@_spi(AdaEngine) import AdaEngine
import Foundation
import Math
import Observation

enum EditorTerrainCreationBackend: String, CaseIterable {
    case heightfield = "Heightfield"
    case mesh = "Mesh Terrain"
}

struct EditorMeshTerrainTarget: Equatable, Identifiable {
    let id: String
    let name: String
}

@MainActor
@Observable
final class EditorTerrainEditingState {
    var lastTarget: String?
    var creationBackend: EditorTerrainCreationBackend = .mesh
    var isSourceBusy = false
    var sourceStatus: String?
    var sourceFailure: String?
    var meshTargetEditorID: String?
    var meshTargets: [EditorMeshTerrainTarget] = []
    var meshSourceName: String?
    var meshHasBinding = false
    @ObservationIgnored var meshControlsTask: Task<Void, Never>?
    @ObservationIgnored var meshControlsGeneration = UUID()
    @ObservationIgnored var meshControlsBinding: MeshTerrain3DBinding?
    @ObservationIgnored var meshSourceEditorID: String?
    @ObservationIgnored var meshPoseQueue = EditorMeshTerrainPoseQueue()
    @ObservationIgnored var meshDragSession: EditorMeshTerrainDragSession?
    @ObservationIgnored var meshGroupDrag: EditorMeshTerrainGroupDrag?
    @ObservationIgnored var meshHistoryQueue = EditorMeshTerrainHistoryQueue()
    @ObservationIgnored var meshSculptPointerActive = false
    @ObservationIgnored var meshBrushPoints: [Point] = []
    @ObservationIgnored var meshBrushLastPoint: Point?
    @ObservationIgnored var meshSculptStroke: EditorMeshTerrainSculptStroke?
    var meshSelectedParts: [MeshTerrainPartSelection] = []
    var meshOperation = "Join"
    var meshContactWidth: Float = 1
    var meshConformDistance: Float = 2
    var meshConformStrength: Float = 1
    @ObservationIgnored var brushRevision: UInt64 = 0
    var sourceTool: EditorTerrainTool = .sculpt
    var dockTab = "Sculpt"
    var sourceManifestURL: URL?
    var sourceAssetFolder: URL? { sourceManifestURL?.deletingLastPathComponent() }
    var sourcePresetName = ""
    var sourceManifest: TerrainManifestAsset?
    var sourceLayerID: UInt16 = 0
    var sourcePrototypeID: UInt16 = 0 {
        didSet { hasPrototypeSelection = true }
    }
    var hasPrototypeSelection = false
    var meshReference = ""
    var textureReference = ""
    var volumeOperand = "Sphere"
    var meshDensity: Double = 0.15
    var vegetationScaleMin: Double = 0.8
    var vegetationScaleMax: Double = 1.2
    var vegetationSlope: Double = 55
    var vegetationSpacing: Double = 0.35
    var fixedSpin = 0.0
    var randomSpin = 360.0
    var heightOffset = 0.0
    var alignToNormal = true
    var usesTextureVariation = true
    var noise = EditorTerrainNoise()
    @ObservationIgnored var sourceActions: EditorTerrainSourceActions?
    @ObservationIgnored var sourceStroke: SourceStroke?
    @ObservationIgnored var sourceTask: Task<Void, Never>?
    @ObservationIgnored var hoverRadius: Float?
    @ObservationIgnored var sourceGeneration = UUID()
    @ObservationIgnored var sourceReleaseRequested = false
    var isEnabled = false
    /// Object joining uses the ordinary selection/transform interaction inside the terrain dock.
    var usesBrush: Bool {
        guard isEnabled, dockTab != "Joining", dockTab != "Height Generator" else { return false }
        if dockTab == "Materials", lastTarget != nil {
            return sourceManifest?.materials?.layers.contains { $0.id == sourceLayerID } == true
        }
        if dockTab == "Mesh Instancing", lastTarget != nil {
            return sourceManifest?.meshPrototypes.contains { $0.id == sourcePrototypeID } == true
        }
        return true
    }
    var mode: EditorTerrainBrushMode = .raise
    var radius: Float = 4
    var strength: Float = 3
    @ObservationIgnored var pointer: Point?
    @ObservationIgnored var hover: Hit?
    @ObservationIgnored var stroke: Stroke?
    // The final stroke sample must survive further motion while the save awaits world access.
    @ObservationIgnored var hoverPointer: Point?

    func clearHover() {
        hoverPointer = nil
        if hover != nil {
            hover = nil
            brushRevision &+= 1
        }
    }

    struct Hit {
        var editorID: String
        var point: Vector3
        var matrix: Transform3D
        var storage: TerrainHeightStorage?
        var queries: TerrainSurfaceQueries?
    }

    struct Stroke {
        var editorID: String
        var original: Terrain3D
        var flattenHeight: Float
        var previousPoint: Vector3
    }
}

extension EditorSceneViewportModel {
    var hasTerrainSelection: Bool {
        guard let id = selectedEditorID, let selected = sceneModel?.entities.first(where: { $0.id == id && $0.enabled }) else { return false }
        return selected.components[EditorBuiltInComponentType.terrain3DSource] != nil || selected.components[EditorTerrainPayload.typeName] != nil
    }

    /// Desktop editing explicitly owns one target. The embedded brush also supports unselected mixed surfaces.
    func editSelectedTerrain() {
        guard hasTerrainSelection else {
            setTerrainEditing(false)
            return
        }
        if terrainEditing.lastTarget != selectedEditorID {
            terrainEditing.lastTarget = selectedEditorID
            terrainEditing.sourceManifest = nil
            terrainEditing.sourceManifestURL = nil
            terrainEditing.sourcePrototypeID = 0
            terrainEditing.hasPrototypeSelection = false
        }
        setTerrainEditing(true)
    }

    func cancelUnreleasedTerrainStroke() {
        // A released source stroke may still be committing its resource and history entry.
        if terrainEditing.stroke != nil || (terrainEditing.isSourceBusy && !terrainEditing.sourceReleaseRequested) {
            endTerrainStroke(cancelled: true)
        }
        terrainEditing.clearHover()
    }

    func setTerrainEditing(_ enabled: Bool) {
        if enabled { decalEditing.setEnabled(false) }
        cancelUnreleasedTerrainStroke()
        endTransformDrag(cancelled: true)
        terrainEditing.isEnabled = enabled
        if enabled {
            setDisplayMode(.threeD)
            refreshTerrainSourceControls()
        } else {
            refreshMeshTerrainControls()
        }
    }

    func createTerrain() {
        endTerrainStroke()
        guard var model = sceneModel else {
            return
        }
        let id = model.addEntity(name: L10n.text("Terrain"), parentID: nil).id
        model.addComponent(typeName: EditorBuiltInComponentType.visibility, to: id)
        guard let index = model.entities.firstIndex(where: { $0.id == id }) else {
            return
        }
        model.entities[index].components[EditorTerrainPayload.typeName] = EditorTerrainPayload.encode(Terrain3D())
        model.editor?.selectedEntity = id
        sceneModel = model
        selectedEditorID = id
        publishTerrainDocument()
        _ = reloadSceneRuntimeIfReady()
        onSelectionChanged?(selectedEntityViewModel(editorID: id, model: model))
    }

    func handleTerrainPointer(at position: Point, began: Bool = false, ended: Bool = false, cancelled: Bool = false) -> Bool {
        guard terrainEditing.usesBrush, displayMode == .threeD else {
            return false
        }
        if let target = terrainEditing.lastTarget, selectedEditorID != target || !hasTerrainSelection { return false }
        if selectedEditorID != nil, !hasTerrainSelection { return false }
        if cancelled {
            terrainEditing.clearHover()
        } else {
            terrainEditing.hoverPointer = position
        }
        // An asynchronous pick may still need the exact release point.
        if terrainEditing.isSourceBusy && terrainEditing.sourceReleaseRequested { return true }
        terrainEditing.pointer = position
        // Input can deliver a burst of motion before the camera advances. Only
        // strokes need the individual events. Hover uses the final frame ray.
        if !began, !ended, !cancelled, terrainEditing.stroke == nil, !terrainEditing.isSourceBusy {
            return true
        }
        if hasTerrainSelection, terrainSourceEntity(for: selectedEditorID) == nil {
            return handleLegacyTerrainPointer(at: position, began: began, ended: ended, cancelled: cancelled)
        }
        if terrainEditing.meshSculptPointerActive || (terrainEditing.stroke == nil && terrainEditing.sourceStroke == nil && isMeshTerrainSource(for: selectedEditorID)) {
            return handleMeshTerrainSculptPointer(at: position, began: began, ended: ended, cancelled: cancelled)
        }
        if handleSourceTerrainPointer(at: position, began: began, ended: ended, cancelled: cancelled) {
            return true
        }
        return handleLegacyTerrainPointer(at: position, began: began, ended: ended, cancelled: cancelled)
    }

    /// Called inside SceneView's world update, after input and camera motion.
    /// Recheck a stationary pointer too: a streamed tile may have just arrived.
    func updateTerrainHover() -> Bool {
        let state = terrainEditing
        guard let point = state.hoverPointer, !state.isSourceBusy, state.stroke == nil else {
            return false
        }
        let next = terrainHoverHit(at: point)
        let previous = state.hover
        guard previous?.editorID != next?.editorID || previous?.point != next?.point || previous?.matrix != next?.matrix
            || previous?.storage !== next?.storage || previous?.queries?.revision != next?.queries?.revision
            || (next != nil && state.hoverRadius != state.radius) else {
            return false
        }
        state.hover = next
        state.hoverRadius = state.radius
        state.brushRevision &+= 1
        return true
    }

    private func terrainHoverHit(at point: Point) -> EditorTerrainEditingState.Hit? {
        guard terrainEditing.usesBrush, displayMode == .threeD, !isCameraOrbiting,
              point.x >= 0, point.y >= 0, point.x < viewportSize.width, point.y < viewportSize.height,
              terrainEditing.lastTarget == nil || selectedEditorID == terrainEditing.lastTarget else {
            return nil
        }
        if let selectedEditorID {
            guard hasTerrainSelection else {
                return nil
            }
            if isMeshTerrainSource(for: selectedEditorID) {
                return meshTerrainSculptHit(at: point, editorID: selectedEditorID).map {
                    .init(editorID: $0.editorID, point: $0.sample.position, matrix: $0.matrix, queries: $0.surface.queries)
                }
            }
            if terrainSourceEntity(for: selectedEditorID) == nil {
                return terrainHit(at: point, lockedTo: selectedEditorID)
            }
        }
        guard let hit = preferredSourceTerrainHit(at: point) else {
            return selectedEditorID == nil ? terrainHit(at: point, lockedTo: nil) : nil
        }
        guard selectedEditorID == nil || selectedEditorID == hit.editorID else {
            return nil
        }
        return .init(editorID: hit.editorID, point: hit.point, matrix: hit.matrix, storage: hit.surface.storage, queries: hit.surface.queries)
    }

    func handleLegacyTerrainPointer(at position: Point, began: Bool = false, ended: Bool = false, cancelled: Bool = false) -> Bool {
        terrainEditing.hover = terrainHit(at: position, lockedTo: terrainEditing.stroke?.editorID ?? terrainEditing.lastTarget)
        if cancelled {
            endTerrainStroke(cancelled: true)
            return true
        }
        if ended {
            endTerrainStroke()
            return true
        }
        if began, let hit = terrainEditing.hover,
           let payload = sceneModel?.entities.first(where: { $0.id == hit.editorID })?.components[EditorTerrainPayload.typeName],
           let terrain = EditorTerrainPayload.decode(payload) {
            selectedEditorID = hit.editorID
            sceneModel?.editor?.selectedEntity = hit.editorID
            terrainEditing.stroke = .init(editorID: hit.editorID, original: terrain, flattenHeight: hit.point.y, previousPoint: hit.point)
            _ = updateTerrainStroke(deltaTime: 1 / 60)
        }
        return true
    }

    func updateTerrainStroke(deltaTime: Float) -> Bool {
        if terrainEditing.meshSculptStroke != nil {
            return updateMeshTerrainSculpt(deltaTime: deltaTime)
        }
        if terrainEditing.sourceStroke != nil {
            return updateSourceTerrainStroke(deltaTime: deltaTime)
        }
        guard var stroke = terrainEditing.stroke, let pointer = terrainEditing.pointer,
              let hit = terrainHit(at: pointer, lockedTo: stroke.editorID),
              let payload = sceneModel?.entities.first(where: { $0.id == stroke.editorID })?.components[EditorTerrainPayload.typeName],
              var terrain = EditorTerrainPayload.decode(payload) else {
            return false
        }
        terrainEditing.hover = hit
        // Resample fast pointer movement so a brush stroke stays continuous.
        let distance = (hit.point - stroke.previousPoint).length
        guard distance.isFinite else {
            return false
        }
        let stride = max(0.05, terrainEditing.radius * 0.25)
        let intervals = (distance / stride).rounded(.up)
        let samples = Int(min(128, max(1, intervals)))
        let offset = hit.point - stroke.previousPoint
        for sample in 1...samples {
            let fraction = Float(sample) / Float(samples)
            let point = stroke.previousPoint + offset * fraction
            EditorTerrainBrush.apply(
                to: &terrain,
                at: point,
                mode: terrainEditing.mode,
                radius: terrainEditing.radius,
                strength: terrainEditing.strength,
                duration: min(deltaTime, 0.05) / Float(samples),
                flattenHeight: stroke.flattenHeight
            )
        }
        stroke.previousPoint = hit.point
        terrainEditing.stroke = stroke
        applyTerrain(terrain, editorID: stroke.editorID)
        return true
    }

    func endTerrainStroke(cancelled: Bool = false) {
        endSourceTerrainStroke(cancelled: cancelled)
        guard let stroke = terrainEditing.stroke else {
            return
        }
        terrainEditing.stroke = nil
        if cancelled {
            applyTerrain(stroke.original, editorID: stroke.editorID)
        } else if let payload = sceneModel?.entities.first(where: { $0.id == stroke.editorID })?.components[EditorTerrainPayload.typeName],
                  EditorTerrainPayload.decode(payload) != stroke.original {
            publishTerrainDocument()
        }
        if let model = sceneModel { onSelectionChanged?(selectedEntityViewModel(editorID: stroke.editorID, model: model)) }
    }

    private func applyTerrain(_ terrain: Terrain3D, editorID: String) {
        guard let index = sceneModel?.entities.firstIndex(where: { $0.id == editorID }) else {
            return
        }
        sceneModel?.entities[index].components[EditorTerrainPayload.typeName] = EditorTerrainPayload.encode(terrain)
        if let runtimeID = entitiesByEditorID[editorID], let entity = world?.getEntityByID(runtimeID) {
            entity.components[Terrain3D.self] = terrain
        }
    }

    func publishTerrainDocument() {
        guard let model = sceneModel, let content = try? model.encodedYAML() else {
            return
        }
        liveSceneEdits.noteAppliedChanges(in: model)
        sceneContent = content
        onDocumentContentChanged?(content)
    }

    func terrainHit(at point: Point, lockedTo editorID: String?) -> EditorTerrainEditingState.Hit? {
        guard !isPerspectiveTransitionActive, let model = sceneModel else {
            return nil
        }
        let camera = cameraState(for: viewportSize)
        guard let ray = EditorPicking.ray(
            point: point,
            viewportSize: viewportSize,
            cameraTransform: camera.transform.matrix,
            projection: camera.projection.makeClipView()
        ) else {
            return nil
        }
        var nearest = Float.infinity
        var result: EditorTerrainEditingState.Hit?
        for entity in model.entities where editorID == nil || entity.id == editorID {
            guard entity.enabled, let payload = entity.components[EditorTerrainPayload.typeName],
                  let terrain = EditorTerrainPayload.decode(payload), let matrix = gizmoWorldMatrix(for: entity.id),
                  let local = EditorPicking.localRay(ray, matrix: matrix),
                  let hit = EditorTerrainBrush.hit(ray: local, terrain: terrain), hit.distance < nearest else { continue }
            nearest = hit.distance
            result = .init(editorID: entity.id, point: hit.point, matrix: matrix)
        }
        return result
    }

    func drawTerrainBrush(in context: inout UIGraphicsContext, size: Size, theme: Theme) {
        guard terrainEditing.usesBrush, displayMode == .threeD, let hit = terrainEditing.hover else {
            return
        }
        let terrain = sceneModel?.entities.first(where: { $0.id == hit.editorID })?.components[EditorTerrainPayload.typeName].flatMap(EditorTerrainPayload.decode)
        guard terrain != nil || hit.storage != nil || hit.queries != nil else {
            return
        }
        // Heightfields have a single surface at XZ. A nearest-triangle search
        // over all resident tiles is only needed for overhangs and mesh terrain.
        let heightfield = hit.storage != nil && terrainEditing.lastTarget == hit.editorID
            && terrainEditing.sourceManifest.map { $0.volumeFileName == nil && $0.meshDocumentFileName == nil } == true
        let normal = heightfield ? Vector3(0, 1, 0) : (try? hit.queries?.closest(to: hit.point, maximumWork: 32_768))?.normal ?? Vector3(0, 1, 0)
        let tangent = normal.cross(abs(normal.y) < 0.9 ? Vector3(0, 1, 0) : Vector3(1, 0, 0)).normalized
        let bitangent = normal.cross(tangent).normalized
        func point(_ index: Int) -> Vector3 {
            let angle = Float(index) / 48 * Float.pi * 2
            let offsetX = Math.cos(angle) * terrainEditing.radius
            let offsetZ = Math.sin(angle) * terrainEditing.radius
            var local = hit.point + tangent * offsetX + bitangent * offsetZ
            if !heightfield, let sample = try? hit.queries?.closest(to: local, maximumDistance: max(1, terrainEditing.radius * 2), maximumWork: 32_768) {
                local = sample.position + sample.normal * 0.04
            } else {
                local.y = (hit.storage?.height(at: Vector2(local.x, local.z)) ?? terrain?.surfaceHeight(at: Vector2(local.x, local.z)) ?? hit.point.y) + 0.04
            }
            return (hit.matrix * Vector4(local, 1)).xyz
        }
        let first = point(0)
        var previous = first
        for segment in 1...48 {
            let next = segment == 48 ? first : point(segment)
            drawProjectedSegment(from: previous, to: next, in: &context, size: size, lineWidth: 3, color: theme.editorColors.blue)
            previous = next
        }
    }
}
