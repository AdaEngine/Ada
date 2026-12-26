@_spi(AdaEngine) import AdaEngine
import Foundation
import Math
import Observation

@Observable
@MainActor
final class EditorModelAssetPreviewModel {
    struct RigMoveGizmo {
        let controlID: String
        let geometry: EditorTransformGizmo
    }

    struct StaticHierarchy {
        let assetID: ObjectIdentifier
        let nodes: [AnimationRigBinding.Node]
        let transforms: [Transform3D]
    }

    var asset: ModelAsset3D? {
        didSet {
            if asset !== oldValue {
                staticHierarchyCache = nil
                installedLibraries = nil
                authoredClips = []
                clearTemporaryPose()
            }
        }
    }
    var previewLighting: AssetHandle<ImageBasedLighting3D>?
    var error: String?
    var isLoading = true
    var selectedAnimation = "Rest pose" {
        didSet {
            if selectedAnimation != oldValue {
                if temporaryPose?.name != selectedAnimation { clearTemporaryPose() }
                updatePlayback()
            }
        }
    }
    var showsBones = false
    var selectedNodeIndices: Set<Int> = []
    var playbackSpeed: Double = 1 {
        didSet { if playbackSpeed != oldValue { updatePlayback() } }
    }
    @ObservationIgnored var bonePress: Point?
    @ObservationIgnored var boneMoved = false
    @ObservationIgnored var onSelectBone: ((Int, Bool) -> Void)?
    @ObservationIgnored var onModifierInput: ((any InputEvent, EditorModelPreviewCamera) -> Bool)?
    var selectedPoseModifierID: String?
    var selectedRigControl: String?
    var showsRigControls = true
    @ObservationIgnored private(set) var rigMoveGizmo: RigMoveGizmo?
    @ObservationIgnored private(set) var rigMoveGizmoRevision: UInt64 = 0
    @ObservationIgnored var rigMoveHighlight: EditorTransformGizmo.Handle? {
        didSet { if rigMoveHighlight != oldValue { rigMoveGizmoRevision &+= 1 } }
    }
    var rigDiagnostics: [AnimationRigDiagnostic] = []
    var ignoredAdditiveRigClips: [String] = []
    var playsAnimation = true {
        didSet { if playsAnimation != oldValue { updatePlayback() } }
    }
    var animationGraph: AnimationGraph? {
        didSet {
            if animationGraph != oldValue {
                if animationGraph != nil { clearTemporaryPose() }
                updatePlayback()
            }
        }
    }
    var animationRepeats = true {
        didSet { if animationRepeats != oldValue { updatePlayback() } }
    }
    var graphEventLog: [String] = []
    var modifierDiagnostics: [AnimationPoseModifierDiagnostic] = []
    /// Morph target weights by name that the preview shows; every target the entity has is set to its entry, so a target removed from
    /// the map needs its default put back by the caller.
    var morphWeights: [String: Float] = [:] { didSet { applyMorphWeights() } }
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var normalizationCache: (ObjectIdentifier, Transform, AABB)?
    @ObservationIgnored var staticHierarchyCache: StaticHierarchy?
    @ObservationIgnored private weak var world: World?
    @ObservationIgnored private var animationRoot: Entity.ID?
    @ObservationIgnored private var voxelRoot: Entity.ID?
    @ObservationIgnored private var temporaryPose: SkeletalAnimationClip?
    @ObservationIgnored private var installedLibraries: [AnimationLibrary]?
    @ObservationIgnored private var authoredClips: [SkeletalAnimationClip] = []
    @ObservationIgnored private var libraryGeneration: UInt64 = 0
    @ObservationIgnored private var appliedLibraryGeneration: UInt64?
    @ObservationIgnored private var pendingSeekTime: Double?
    @ObservationIgnored private var modifierStack: AnimationModifierStack?
    @ObservationIgnored private var rigGraph: AnimationRigGraph?
    @ObservationIgnored private var modifierNodeIndices: [String: Int] = [:]

    func modifierNodeIndex(_ id: String) -> Int? { modifierNodeIndices[id] }

    func installPoseModifiers(_ stack: AnimationModifierStack?) throws {
        if let stack {
            try stack.validate()
            guard let rig = asset?.animationRig, stack.binding.isCompatible(with: rig) else { throw AnimationPoseModifierError.incompatibleRig }
        }
        modifierStack = stack
        modifierNodeIndices = stack.map { Dictionary(uniqueKeysWithValues: $0.binding.nodes.enumerated().map { ($0.element.id, $0.offset) }) } ?? [:]
        updatePlayback()
    }

    func installRigGraph(_ graph: AnimationRigGraph?) throws {
        if let graph {
            guard let rig = asset?.animationRig, graph.binding.isCompatible(with: rig) else { throw AnimationRigGraphError.incompatibleRig }
            if var player = capturedAnimationPlayer() { try player.setRigGraph(graph) } else { try graph.validate() }
        }
        guard rigGraph != graph else {
            return
        }
        rigGraph = graph
        updatePlayback()
    }

    func setRigPreviewControl(_ id: String, target: AnimationRigGraph.Target?) throws {
        guard let world, let animationRoot, let root = world.getEntityByID(animationRoot),
            var component = root.components[ModelAnimation3DComponent.self]
        else { return }
        try component.player.setRigControl(id, input: target.map { .init(target: $0) })
        root.components[ModelAnimation3DComponent.self] = component
        rigDiagnostics = component.player.rigDiagnostics
    }

    func rigHandles() -> [EditorSkeleton3DOverlay.RigHandle] {
        guard showsRigControls, let player = capturedAnimationPlayer(), let graph = player.rigGraph else {
            return []
        }
        let normalization = normalizationTransform.matrix
        return graph.controls.compactMap { control in
            guard let target = player.rigControlTarget(control.id) else {
                return nil
            }
            let effector = graph.solver.effectors.first { $0.control == control.id }
            let boneName = effector.flatMap { goal in graph.binding.nodes.first { $0.id == goal.bone }?.name } ?? control.name
            let color = EditorRigControlSide(boneName: boneName).color
            let selected = control.id == selectedRigControl
            return .init(
                transform: normalization * target.matrix,
                shape: control.shape,
                color: color,
                selected: selected,
                pinned: effector?.pinned == true,
                showsAxes: selected && rigMoveGizmo?.controlID != control.id
            )
        }
    }

    func updateRigMoveGizmo(camera: EditorModelPreviewCamera, enabled: Bool) {
        guard enabled, showsRigControls, let id = selectedRigControl,
            let target = capturedAnimationPlayer()?.rigControlTarget(id)
        else {
            if rigMoveGizmo != nil {
                rigMoveGizmo = nil
                rigMoveGizmoRevision &+= 1
            }
            return
        }
        let parent = normalizationTransform.matrix
        let viewProjection = camera.viewProjection
        let viewportSize = camera.viewportSize
        let currentOrigin = (parent * Vector4(target.position, 1)).xyz
        if let frame = rigMoveGizmo, frame.controlID == id, frame.geometry.origin == currentOrigin,
            frame.geometry.parentMatrix == parent, frame.geometry.viewProjection == viewProjection, frame.geometry.size == viewportSize {
            return
        }
        let geometry = EditorTransformGizmo(
            tool: .translate,
            transform: Transform(position: target.position),
            parent: parent,
            viewProjection: viewProjection,
            size: viewportSize,
            is2D: false,
            screenScale: min(1, max(0.65, min(viewportSize.width, viewportSize.height) / 360)),
            showsEndOnAxes: true
        )
        if geometry != nil || rigMoveGizmo != nil {
            rigMoveGizmo = geometry.map { .init(controlID: id, geometry: $0) }
            rigMoveGizmoRevision &+= 1
        }
    }

    /// Compiles before publication. A bad library leaves the previous rendered player intact.
    @discardableResult
    func installAnimationLibraries(
        _ libraries: [AnimationLibrary], retiming move: EditorAnimationKeyMove? = nil
    ) throws -> [SkeletalAnimationClip] {
        guard let rig = asset?.animationRig else {
            if libraries.isEmpty {
                return []
            }
            throw AssetError.message("Model has no animation rig.")
        }
        if installedLibraries == libraries {
            return authoredClips
        }
        var clips: [SkeletalAnimationClip] = []
        if let move, installedLibraries?.count == 1, installedLibraries?.first == move.original,
            libraries.count == 1, libraries.first == move.updated, let retimed = try move.applying(to: authoredClips) {
            clips = retimed
        } else {
            var names = Set(asset?.animationClips.map(\.name) ?? [])
            for library in libraries {
                for clip in try library.compiledClips(for: rig) {
                    guard names.insert(clip.name).inserted else { throw AssetError.message("Animation reference collision.") }
                    clips.append(clip)
                }
            }
        }
        installedLibraries = libraries
        authoredClips = clips
        libraryGeneration &+= 1
        updatePlayback()
        return clips
    }

    /// Sample authored data before modifiers. Prepared tracks share their key buffers,
    /// while the displayed ECS player keeps its clock, constraints and pending events.
    func sampleClip(_ clip: AnimationLibraryClip, in library: AnimationLibrary, at time: Double) throws -> SkeletalAnimationPlayer {
        guard time.isFinite, let rig = asset?.animationRig,
            installedLibraries?.count == 1, installedLibraries?.first == library
        else {
            return try library.sample(clipID: clip.id, at: time)
        }
        let name = library.runtimeName(for: clip.id)
        var player = try SkeletalAnimationPlayer(rig: rig, clips: authoredClips)
        player.repeats = clip.repeats
        try player.play(name, transitionDuration: 0, startTime: time)
        player.isPlaying = false
        return player
    }

    /// Keep a single transient clip outside the library and its serialized key limits.
    func presentPose(_ pose: SkeletalAnimationClip, in library: AnimationLibrary, at clock: Double) throws {
        try installAnimationLibraries([library])
        playsAnimation = false
        animationGraph = nil
        temporaryPose = pose
        libraryGeneration &+= 1
        selectedAnimation = pose.name
        seekGraph(to: clock)
    }

    private func clearTemporaryPose() {
        guard temporaryPose != nil else {
            return
        }
        temporaryPose = nil
        libraryGeneration &+= 1
    }

    func capturedAnimationPlayer() -> SkeletalAnimationPlayer? {
        guard let world, let animationRoot else {
            return nil
        }
        return world.getEntityByID(animationRoot)?.components[ModelAnimation3DComponent.self]?.player
    }

    // The ECS player is not observable. Publish explicit seeks so that paused
    // controls can update immediately without scheduling a polling timer.
    private var seekRevision: UInt64 = 0
    var playbackTime: Double {
        _ = seekRevision
        return capturedAnimationPlayer()?.time ?? pendingSeekTime ?? 0
    }

    func load(_ document: EditorAssetDocument) {
        load(path: document.absolutePath)
    }

    func load(path: String?, resourceRoot: URL? = nil) {
        loadTask?.cancel()
        asset = nil
        normalizationCache = nil
        world = nil
        installedLibraries = nil
        authoredClips = []
        appliedLibraryGeneration = nil
        animationRoot = nil
        voxelRoot = nil
        pendingSeekTime = nil
        error = nil
        isLoading = true
        loadTask = Task { [weak self] in
            do {
                guard let path else { throw AssetError.message("Model file is unavailable.") }
                let loaded: ModelAsset3D?
                if let resourceRoot {
                    loaded = try await Self.loadAuthoringModel(path: path, resourceRoot: resourceRoot)
                } else {
                    loaded = try await AssetsManager.load(ModelAsset3D.self, at: path).asset
                }
                let lightingPath = Bundle.editor.resourceURL?.appendingPathComponent("Assets/PreviewLighting/Studio.ibl").path
                let lighting = try await AssetsManager.load(ImageBasedLighting3D.self, at: lightingPath ?? "Assets/PreviewLighting/Studio.ibl")
                try Task.checkCancellation()
                guard let asset = loaded else { throw AssetError.message("Model has not loaded.") }
                self?.previewLighting = lighting
                self?.asset = asset
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else {
                    return
                }
                self?.error = error.localizedDescription
            }
            self?.isLoading = false
        }
    }

    func cancel() { loadTask?.cancel() }

    @concurrent
    private static func loadAuthoringModel(path: String, resourceRoot: URL) async throws -> ModelAsset3D {
        try Task.checkCancellation()
        let url = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
        let model = try await ModelAsset3D(
            gltfAt: url,
            loader: NativeGLTFLoader(resourceRoot: resourceRoot, maximumTotalBytes: 32 * 1024 * 1024)
        )
        try Task.checkCancellation()
        return model
    }

    func bind(to world: World) {
        self.world = world
        appliedLibraryGeneration = nil
        animationRoot = world.getEntities().first { $0.components[ModelAnimation3DComponent.self] != nil }?.id
        voxelRoot = world.getEntities().first { $0.components[VoxelAnimationPlayback3DComponent.self] != nil }?.id
        updatePlayback()
        if let time = pendingSeekTime { seekGraph(to: time) }
        applyMorphWeights()
    }

    private func applyMorphWeights() {
        guard let world, !morphWeights.isEmpty else {
            return
        }
        for entity in world.getEntities() {
            guard var component = entity.components[MorphWeights3DComponent.self] else { continue }
            var changed = false
            for (name, weight) in morphWeights where weight.isFinite {
                if component.weight(named: name) != weight, component.setWeight(weight, named: name) { changed = true }
            }
            if changed { entity.components[MorphWeights3DComponent.self] = component }
        }
    }

    /// Whether the previewed asset is a MagicaVoxel scene with animation to play.
    var hasVoxelAnimation: Bool { asset?.voxelTimeline != nil }

    /// Frame count and rate of the voxel timeline, for display.
    var voxelTimelineDescription: String? {
        asset?.voxelTimeline.map { "\($0.frameCount) frames at \(Int($0.framesPerSecond)) fps" }
    }

    private func updateVoxelPlayback() {
        guard let world, let voxelRoot, let root = world.getEntityByID(voxelRoot),
            var playback = root.components[VoxelAnimationPlayback3DComponent.self]
        else { return }
        playback.isPlaying = playsAnimation
        root.components[VoxelAnimationPlayback3DComponent.self] = playback
    }

    private func updatePlayback() {
        updateVoxelPlayback()
        guard let world, let animationRoot, let root = world.getEntityByID(animationRoot),
            var component = root.components[ModelAnimation3DComponent.self]
        else { return }
        do {
            let priorClock = component.player.time
            let replacedLibrary = appliedLibraryGeneration != libraryGeneration
            if replacedLibrary {
                let clock = component.player.time
                var clips = (asset?.animationClips ?? []) + authoredClips
                if let temporaryPose { clips.append(temporaryPose) }
                component.player = try SkeletalAnimationPlayer(rig: component.player.rig, clips: clips)
                component.player.seek(to: clock)
            }
            component.player.repeats = animationRepeats
            component.player.speed = playbackSpeed.isFinite ? playbackSpeed : 1
            if let animationGraph {
                if component.player.graph != animationGraph {
                    let clock = replacedLibrary ? priorClock : component.player.graph == nil ? 0 : component.player.time
                    try component.player.play(animationGraph, transitionDuration: 0)
                    component.player.seek(to: clock)
                }
                component.player.isPlaying = playsAnimation
            } else if animation.isEmpty {
                component.player = try SkeletalAnimationPlayer(rig: component.player.rig, clips: component.player.clips)
            } else {
                if component.player.clipIndex.map({ component.player.clips[$0].name }) != animation {
                    try component.player.play(animation, transitionDuration: 0, startTime: replacedLibrary ? priorClock : 0)
                }
                component.player.isPlaying = playsAnimation
            }
            let modifiers = modifierStack?.modifiers ?? []
            if component.player.poseModifiers != modifiers {
                let binding = modifierStack?.binding ?? AnimationRigBinding(rig: component.player.rig, sourceAsset: "")
                try component.player.setPoseModifiers(modifiers, binding: binding)
            }
            if component.player.rigGraph != rigGraph { try component.player.setRigGraph(rigGraph) }
            root.components[ModelAnimation3DComponent.self] = component
            modifierDiagnostics = component.player.modifierDiagnostics
            rigDiagnostics = component.player.rigDiagnostics
            ignoredAdditiveRigClips = component.player.ignoredAdditiveRigClips
            appliedLibraryGeneration = libraryGeneration
            self.error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func seekGraph(to time: Double) {
        guard time.isFinite else {
            return
        }
        defer { seekRevision &+= 1 }
        guard let world, let animationRoot, let root = world.getEntityByID(animationRoot),
            var component = root.components[ModelAnimation3DComponent.self]
        else {
            pendingSeekTime = time
            return
        }
        pendingSeekTime = nil
        component.player.seek(to: time)
        root.components[ModelAnimation3DComponent.self] = component
        if modifierDiagnostics != component.player.modifierDiagnostics { modifierDiagnostics = component.player.modifierDiagnostics }
        if rigDiagnostics != component.player.rigDiagnostics { rigDiagnostics = component.player.rigDiagnostics }
    }

    func pollGraphEvents(in world: World) {
        if let animationRoot, let player = world.getEntityByID(animationRoot)?.components[ModelAnimation3DComponent.self]?.player {
            if modifierDiagnostics != player.modifierDiagnostics { modifierDiagnostics = player.modifierDiagnostics }
            if rigDiagnostics != player.rigDiagnostics { rigDiagnostics = player.rigDiagnostics }
            if ignoredAdditiveRigClips != player.ignoredAdditiveRigClips { ignoredAdditiveRigClips = player.ignoredAdditiveRigClips }
        }
        guard animationGraph != nil, world.supportsEventDelivery else {
            return
        }
        let events = Events<ModelAnimation3DEvent>(from: world)
        events.update(from: world)
        let messages = events.wrappedValue.filter { $0.modelRoot == animationRoot }.map {
            "\($0.animation.clip): \($0.animation.marker.name) · \($0.animation.marker.payload)"
        }
        if !messages.isEmpty { graphEventLog = Array((graphEventLog + messages).suffix(8)) }
    }

    var animationNames: [String] { ["Rest pose"] + (asset?.animationClips.map(\.name) ?? []) }
    var animation: String { selectedAnimation == "Rest pose" ? "" : selectedAnimation }

    var normalizationTransform: Transform { normalization().1 }
    var normalizedBounds: AABB { normalization().2 }

    private func normalization() -> (ObjectIdentifier?, Transform, AABB) {
        guard let asset else {
            return (nil, Transform(), .empty)
        }
        let id = ObjectIdentifier(asset)
        if let cached = normalizationCache, cached.0 == id {
            return (id, cached.1, cached.2)
        }
        let bounds = Self.bounds(of: asset)
        let extent = max(bounds.halfExtents.x, max(bounds.halfExtents.y, bounds.halfExtents.z))
        let scale = extent > 0.0001 ? 1.5 / extent : 1
        let transform = Transform(scale: Vector3(scale), position: -bounds.center * scale)
        let normalized = AABB(center: .zero, halfExtents: bounds.halfExtents * scale)
        normalizationCache = (id, transform, normalized)
        return (id, transform, normalized)
    }

    static func bounds(of asset: ModelAsset3D) -> AABB {
        var minimum = Vector3(Float.greatestFiniteMagnitude)
        var maximum = Vector3(-Float.greatestFiniteMagnitude)
        var visited: Set<Int> = []
        func visit(_ index: Int, parent: Transform3D) {
            guard asset.nodes.indices.contains(index), visited.insert(index).inserted else {
                return
            }
            let node = asset.nodes[index]
            let transform = parent * node.transform
            if let meshIndex = node.meshIndex, asset.meshes.indices.contains(meshIndex) {
                let box = asset.meshes[meshIndex].bounds
                for x in [box.min.x, box.max.x] {
                    for y in [box.min.y, box.max.y] {
                        for z in [box.min.z, box.max.z] {
                            let point = (transform * Vector4(x, y, z, 1)).xyz
                            for axis in 0..<3 {
                                minimum[axis] = min(minimum[axis], point[axis])
                                maximum[axis] = max(maximum[axis], point[axis])
                            }
                        }
                    }
                }
            }
            for child in node.children { visit(child, parent: transform) }
        }
        let scene = asset.defaultScene ?? 0
        if asset.scenes.indices.contains(scene) {
            for root in asset.scenes[scene] { visit(root, parent: .identity) }
        }
        return minimum.x == Float.greatestFiniteMagnitude ? .empty : AABB(min: minimum, max: maximum)
    }
}

enum EditorRigControlSide: CaseIterable {
    case body, right, left

    init(boneName: String) {
        let name = boneName.lowercased()
        if name.hasSuffix(".r") || name.hasSuffix("_r") || name.contains("right") {
            self = .right
        } else if name.hasSuffix(".l") || name.hasSuffix("_l") || name.contains("left") {
            self = .left
        } else {
            self = .body
        }
    }

    var title: String {
        switch self {
        case .body: "Body"
        case .right: "Right Side"
        case .left: "Left Side"
        }
    }

    var color: Color {
        switch self {
        case .body: Color(0.78, 0.54, 1, 1)
        case .right: Color(0.36, 0.63, 1, 1)
        case .left: Color(1, 0.47, 0.51, 1)
        }
    }
}

struct EditorModelAssetPreview: View {
    let document: EditorAssetDocument
    let workbench: EditorWorkbenchViewModel
    private var workspace: EditorAnimationAssetWorkspace { workbench.animationWorkspace(for: document) }

    var body: some View {
        ZStack {
            EditorAnimationAssetViewport(
                workspace: workspace,
                scenePlacement: EditorModelScenePlacement(workspace: workspace, workbench: workbench)
            )
        }
        .accessibilityIdentifier("AdaEditor.ModelPreview")
    }
}

struct EditorModelScenePlacement: View {
    let workspace: EditorAnimationAssetWorkspace
    let workbench: EditorWorkbenchViewModel
    private var document: EditorAssetDocument { workspace.document }
    private var model: EditorModelAssetPreviewModel { workspace.preview }
    @Environment(\.theme) private var theme

    var body: some View {
        let scenes = targetScenes
        let title = scenes.count > 1 ? L10n.tr("Add to Scene…") : L10n.tr("Add to Scene")
        Group {
            if scenes.count > 1 {
                ContextMenuButton(items: scenes.map { scene in
                    ContextMenuCommand(title: scene.relativePath) { place(in: scene.id) }
                }) {
                    label(title)
                }
            } else {
                Button {
                    if let scene = scenes.first { place(in: scene.id) }
                } label: {
                    label(title)
                }
            }
        }
        .buttonStyle(EditorAnimationButtonStyle(colors: theme.editorColors, prominent: true))
        .disabled(!canPlace || scenes.isEmpty)
        .accessibilityIdentifier("AdaEditor.ModelPreview.AddToScene")
    }

    private func label(_ title: String) -> some View {
        Text(title).font(.system(size: 12)).lineLimit(1)
            .frame(minHeight: EditorAnimationModelMetrics.buttonSize)
            .fixedSize(horizontal: true, vertical: false)
    }

    private var canPlace: Bool {
        model.asset != nil && document.assetReference != nil && workspace.library?.isDirty != true
            && (workspace.mode != .graph || workspace.graph.validGraph != nil)
    }

    private var targetScenes: [EditorSceneDocument] {
        workbench.openDocuments.compactMap { document in
            guard case let .scene(scene) = document, !scene.isReadOnly, scene.sceneModel != nil else {
                return nil
            }
            return scene
        }
    }

    private func place(in sceneID: String) {
        guard canPlace, targetScenes.contains(where: { $0.id == sceneID }) else {
            return
        }
        if ["glb", "gltf"].contains(document.fileExtension.lowercased()) {
            let animation = model.animation
            let autoplay = model.playsAnimation
            let repeats = model.animationRepeats
            let graph = workspace.mode == .graph ? workspace.graph.validGraph : nil
            let library = workspace.library
            workspace.run {
                _ = try await workbench.addAnimatedModelAsset(
                    document,
                    to: sceneID,
                    animation: animation,
                    autoplay: autoplay,
                    repeats: repeats,
                    graph: graph,
                    library: library
                )
            }
        } else {
            workbench.addModelAsset(document, to: sceneID, animation: model.animation, autoplay: model.playsAnimation)
        }
    }
}

extension EditorWorkbenchViewModel {
    @discardableResult
    func addModelAsset(
        _ asset: EditorAssetDocument,
        to documentID: String,
        animation: String = "",
        autoplay: Bool = false,
        animationGraph: AnimationGraph? = nil,
        animationLibraries: [String] = [],
        repeats: Bool = true
    ) -> Bool {
        guard let reference = asset.assetReference, asset.kind == .model3D,
            let document = sceneDocument(id: documentID), !document.isReadOnly, document.sceneModel != nil
        else {
            return false
        }
        let graphValue: EditorSceneValue?
        do { graphValue = try animationGraph.map(EditorAnimationGraphPayload.encode) } catch { return false }
        selectDocument(id: documentID)
        updateSceneModelDocument(id: documentID, status: "Model added") { scene in
            let entity = scene.addEntity(template: .importedModel3D, parentID: scene.editor?.selectedEntity)
            guard let index = scene.entities.firstIndex(where: { $0.id == entity.id }) else {
                return
            }
            scene.entities[index].name = URL(fileURLWithPath: asset.title).deletingPathExtension().lastPathComponent
            scene.entities[index].components[EditorBuiltInComponentType.model3DSource] = [
                "source": .string(reference), "animation": .string(animation), "autoplay": .bool(autoplay), "repeats": .bool(repeats),
            ]
            scene.entities[index].components[EditorBuiltInComponentType.model3DSource]?["animationGraph"] = graphValue
            if !animationLibraries.isEmpty {
                scene.entities[index].components[EditorBuiltInComponentType.model3DSource]?["animationLibraries"] = .array(animationLibraries.map(EditorSceneValue.string))
            }
        }
        return true
    }
}
