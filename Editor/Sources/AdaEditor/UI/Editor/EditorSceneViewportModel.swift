#if os(Android)
import Android
#endif
@_spi(Internal) import AdaApp
@_spi(AdaEngine) import AdaEngine
import Foundation
import Math

enum EditorSceneViewportDisplayMode: String {
    case twoD = "2D"
    case threeD = "3D"
}

enum EditorSceneViewportRenderingMode: String, CaseIterable {
    case shaded = "Shaded"
    case wireframe = "Wireframe"
    case shadedWireframe = "Shaded + Wireframe"

    var debugView: DebugView3D {
        switch self {
        case .shaded: .none
        case .wireframe: .wireframe
        case .shadedWireframe: .shadedWireframe
        }
    }
}

enum EditorSceneViewportTool: String, CaseIterable {
    case select = "Select"
    case translate = "Move"
    case scale = "Scale"
    case rotate = "Rotate"

    var shortcut: KeyCode {
        switch self {
        case .select: .num1
        case .translate: .num2
        case .scale: .num3
        case .rotate: .num4
        }
    }
}

@MainActor
final class EditorSceneViewportModel {
    static let twoDCameraDepth: Float = -10
    private static let maximumTwoDZoom: Float = 150

    weak var world: World?
    private weak var sceneApplication: AppWorlds?
    private var isImmersive = false
    private var spatialEdit: SpatialEdit?
    private struct SpatialEdit {
        let editorID: String
        let startContent: String
        let startPayload: EditorComponentPayload
    }
    private var cameraEntityID: Entity.ID?
    private var sceneEnvironmentCameraID: Entity.ID?
    private var cinematicShot: EditorCinematicSequence.Sample?
    private var cinematicPlaybackID: UUID?
    private var cinematicCueTime: Double?
    private var cinematicSound: [String: AudioPlaybackController] = [:]
    var displayMode: EditorSceneViewportDisplayMode = .twoD
    var renderingMode: EditorSceneViewportRenderingMode = .shaded
    var viewportSize: Size = .zero
    var entitiesByEditorID: [String: Entity.ID] = [:]
    private var editorIDsByEntityID: [Entity.ID: String] = [:]
    var sceneContent = ""
    private var storedScene: EditorSceneModel?
    private var entityIndices: [String: Int] = [:]
    private(set) var previewMatrices: [String: Transform3D] = [:]
    private var childrenByParent: [String: [String]] = [:]
    var sceneModel: EditorSceneModel? {
        get { storedScene }
        set {
            let changed = storedScene?.entities != newValue?.entities
            storedScene = newValue
            decalEditing.sync(ownerID: selectedEditorID, model: sceneModel)
            guard changed else {
                return
            }
            entityIndices.removeAll(keepingCapacity: true)
            childrenByParent.removeAll(keepingCapacity: true)
            previewMatrices.removeAll(keepingCapacity: true)
            markerPositions = newValue?.entities.enumerated().map { index, entity in
                if entityIndices[entity.id] == nil { entityIndices[entity.id] = index }
                if let parent = entity.parent { childrenByParent[parent, default: []].append(entity.id) }
                return Self.marker(for: entity)
            } ?? []
            meshEditing.sync(sceneModel)
            csgPreview.refresh(sceneModel, viewport: self)
        }
    }

    func indexedEntity(_ id: String) -> EditorSceneEntity? {
        guard let index = entityIndices[id] else {
            return nil
        }
        return storedScene?.entities[index]
    }

    func previewMatrix(for id: String) -> Transform3D? {
        if let matrix = previewMatrices[id] {
            return matrix
        }
        let matrix = gizmoWorldMatrix(for: id)
        previewMatrices[id] = matrix
        return matrix
    }

    private func invalidatePreviewMatrices(under root: String) {
        guard !previewMatrices.isEmpty else {
            return
        }
        var pending = [root]
        var visited = Set<String>()
        while let id = pending.popLast() {
            guard visited.insert(id).inserted else { continue }
            if previewMatrices[id] != nil { previewMatrices[id] = nil }
            if let children = childrenByParent[id] { pending.append(contentsOf: children) }
        }
    }

    private static func marker(for entity: EditorSceneEntity) -> MarkerPosition? {
        guard let payload = entity.components[EditorBuiltInComponentType.transform],
              let position = markerPosition(from: payload) else {
            return nil
        }
        return MarkerPosition(id: entity.id, position: position)
    }
    private struct MarkerPosition {
        let id: String
        let position: Vector3
    }
    private var markerPositions: [MarkerPosition?] = []
    private(set) var sceneSourceURL: URL?
    var shaderPreview: [URL: Data] = [:]
    private(set) var sceneResourceRootURL: URL?
    var terrainSourceContext: (application: AppWorlds, assetsRoot: URL)? {
        guard let application = sceneApplication, let root = sceneResourceRootURL ?? sceneSourceURL?.deletingLastPathComponent() else {
            return nil
        }
        return (application, root)
    }
    private var scriptableObjectCatalog: [EditorScriptableObjectDescriptor] = []
    var selectedEditorID: String? {
        didSet {
            decalEditing.sync(ownerID: selectedEditorID, model: sceneModel)
            if selectedEditorID != oldValue, terrainEditing.isEnabled { refreshTerrainSourceControls() }
        }
    }
    var showsEntityMarkers = false
    let terrainEditing = EditorTerrainEditingState()
    let decalEditing = EditorDecalEditing()
    let meshEditing = EditorMeshEditing()
    var showsMeshColliders = false
    let csgPreview = EditorCSGPreview()
    private(set) var csgTargets: [String: EditorCSGScene.PreviewTarget] = [:]

    func csgEntity(for id: String) -> Entity? {
        if let target = csgTargets[id], let entity = world?.getEntityByID(target.entityID) {
            return entity
        }
        return runtimeEntity(for: id)
    }
    func withCSGWorldAccess(_ operation: @MainActor () throws -> Void) async throws {
        if let sceneApplication {
            try await sceneApplication.withWorldAccess(operation)
        } else {
            try operation()
        }
    }
    private(set) var activeTool: EditorSceneViewportTool = .translate
    private(set) var isAnnotating = false
    var annotationEntityIDs: [String] = []
    var onAnnotateEntity: ((String) -> Void)?
    var onCancelAnnotation: (() -> Void)?
    private(set) var hoveredGizmoHandle: EditorTransformGizmo.Handle?
    var presentedGizmo: PresentedGizmo?
    var activeGizmoHandle: EditorTransformGizmo.Handle? { transformDrag?.interaction.handle }

    var twoDCenter = Vector2.zero
    var twoDZoom: Float = maximumTwoDZoom
    var threeDPosition = Vector3(0, 6, -10)
    var threeDYaw: Float = 0
    var threeDPitch: Float = -0.42
    var perspectiveBlend: Float = 0

    private var lastPinchScale: Float?
    private var pressedKeys: Set<KeyCode> = []
    private var depthGridEntityIDs: [Entity.ID] = []
    private var lastMousePosition: Point?
    private var mouseDownPosition: Point?
    private var transformDrag: TransformDrag?
    private var transformInspectorUpdateTask: Task<Void, Never>?
    private var sceneLoadTask: Task<Void, Never>?
    let liveSceneEdits = EditorSceneLiveEdits()
    var liveSceneSourceURL: URL? { sceneSourceURL }
    var liveSceneLoadsPhysics: Bool { isImmersive }
    var hasHostedSceneApplication: Bool { sceneApplication != nil }
    private var presentationPauseTask: Task<Void, Never>?
    private var isPresentationActive = true
    private var sceneLoadGeneration = 0
    private var previewActiveUntil: ContinuousClock.Instant?
    private weak var observedGame: SceneViewFrameSource?
    private var observedGameFrame = 0
    private var lastGameProgress = ContinuousClock.now

    func invalidatePreviewFrame() {
        previewActiveUntil = nil
    }

    func preparePreviewFrame() {
        // Start the temporal settling interval only when a new render target
        // has been scheduled. A hidden tab may stay suspended for much longer.
        if previewActiveUntil == nil {
            previewActiveUntil = ContinuousClock.now.advanced(by: .milliseconds(500))
        }
    }

    var canReusePlayPreview: Bool {
        guard displayMode == .threeD, sceneLoadTask == nil, loadedSceneAwaitingPresentation == nil,
              cameraEntityID != nil, transformDrag == nil, spatialEdit == nil,
              !isCameraOrbiting, !isPerspectiveTransitionActive, pressedKeys.isEmpty,
              let previewActiveUntil, ContinuousClock.now >= previewActiveUntil,
              world?.getResource(EditorSkeleton3DOverlay.self)?.isEnabled != true else { return false }
        #if os(macOS) || os(Windows)
            if EditorAgentMCPTools.shared.activeViewModel?.windowPlayer?.rendering == true {
                return true
            }
        #endif
        guard let game = SceneViewFrameRegistry.latest(label: EditorGameFrameCapture.gameLabel),
              game.frameSequence > 0 else { return false }
        let now = ContinuousClock.now
        if observedGame !== game || observedGameFrame != game.frameSequence {
            observedGame = game
            observedGameFrame = game.frameSequence
            lastGameProgress = now
        }
        // A minimized player can stay registered without producing any frames.
        return now < lastGameProgress.advanced(by: .seconds(1))
    }

    private var waitsForLoadedSceneFrame = false
    private var loadedSceneAwaitingPresentation: Int?
    private var onSceneLoadingChanged: ((Bool) -> Void)?
    private var onSceneLoadingProgress: ((EditorSceneLoadingProgress) -> Void)?
    private var onSceneLoaded: ((EditorSceneRuntimeLoadResult) -> Void)?
    private var suppressSelectionOnPointerEnd = false
    private var isTwoDPanning = false
    private var isThreeDRotating = false
    private var lastTouchPosition: Point?
    private var touchDownPosition: Point?

    var onSelectEntity: ((String?) -> Void)?
    var onSelectionChanged: ((EditorInspectorSidebarViewModel.SelectedEntity?) -> Void)?
    private var onLocomotionInspectorChanged: ((String, EditorLocomotionInspectorState) -> Void)?
    var onDocumentContentChanged: ((String) -> Void)?
    private(set) var onTransformChanged: ((String, EditorComponentPayload) -> Void)?

    private struct TransformDrag {
        var editorID: String
        var startContent: String
        var startPayload: EditorComponentPayload
        var interaction: EditorTransformGizmo.Drag
    }

    struct CameraState {
        var projection: Projection
        var transform: Transform
        var renderGraphLabel: RenderGraph.Label
    }

    @discardableResult
    func configure(
        sceneContent: String,
        model preparedModel: EditorSceneModel? = nil,
        sourceURL: URL? = nil,
        resourceRootURL: URL? = nil,
        scriptableObjectCatalog: [EditorScriptableObjectDescriptor] = [],
        isHistoryChange: Bool = false,
        replacesDocument: Bool = false,
        onSelectionChanged: @escaping (EditorInspectorSidebarViewModel.SelectedEntity?) -> Void,
        onDocumentContentChanged: @escaping (String) -> Void,
        onTransformChanged: ((String, EditorComponentPayload) -> Void)? = nil,
        onLocomotionInspectorChanged: ((String, EditorLocomotionInspectorState) -> Void)? = nil
    ) -> EditorSceneRuntimeLoadResult? {
        let contentChanged = self.sceneContent != sceneContent
        let contextChanged = (replacesDocument && contentChanged) || sceneSourceURL != sourceURL || sceneResourceRootURL != resourceRootURL
        if contextChanged {
            csgPreview.clear()
            csgTargets = [:]
            meshEditing.cancelGesture()
            meshEditing.resetAsset()
        }
        self.sceneSourceURL = sourceURL
        self.sceneResourceRootURL = resourceRootURL
        self.scriptableObjectCatalog = scriptableObjectCatalog
        self.onSelectionChanged = onSelectionChanged
        self.onLocomotionInspectorChanged = onLocomotionInspectorChanged
        self.onDocumentContentChanged = onDocumentContentChanged
        self.onTransformChanged = onTransformChanged
        self.onSelectEntity = { [weak self] editorID in
            self?.selectEntity(editorID)
        }

        // A live drag updates the runtime/Inspector; publish one document edit on release.
        // Redraws still carry the last published document until then.
        if transformDrag?.startContent == sceneContent || spatialEdit?.startContent == sceneContent {
            return nil
        }
        guard contentChanged || contextChanged else {
            return nil
        }
        let previousModel = sceneModel
        let incomingModel = preparedModel ?? EditorSceneFileLoader.model(from: sceneContent)
        let runtimeMatches = previousModel.map { previous in
            incomingModel.map { previous.hasSameRuntimeContent(as: $0) } ?? false
        } ?? (incomingModel == nil)
        let runtimeChanged = !runtimeMatches || contextChanged
        let supersedingHistory = isHistoryChange && !contextChanged && terrainEditing.meshHistoryQueue.isRunning
        // Cancel against the previous document; rollback must never overwrite incoming fields.
        if runtimeChanged {
            _ = cancelActiveMeshTerrainTransform()
            if !supersedingHistory { endTerrainStroke(cancelled: true) }
            terrainEditing.hover = nil
            meshEditing.cancelGesture()
        }
        cancelTransformInspectorUpdate()
        self.sceneContent = sceneContent
        transformDrag = nil
        hoveredGizmoHandle = nil
        sceneModel = incomingModel
        guard let model = incomingModel else {
            if supersedingHistory { endTerrainStroke(cancelled: true) }
            return nil
        }
        selectedEditorID = model.editor?.selectedEntity
        let retainedHistory = isHistoryChange && runtimeChanged && !contextChanged && sceneLoadTask == nil
            && previousModel.map { restoreMeshTerrainHistory(previous: $0, next: model, sourceURL: sourceURL) } == true
        if runtimeChanged && !retainedHistory && supersedingHistory { endTerrainStroke(cancelled: true) }
        var loadResult: EditorSceneRuntimeLoadResult?
        if runtimeChanged && !retainedHistory {
            // Session updates must go through the full loader's asset scope.
            if !contextChanged && liveSceneEdits.isReady && world?.getResource(EditorSessionSceneAssets.self) == nil {
                liveSceneEdits.submit(model, in: self)
            } else {
                loadResult = reloadSceneRuntimeIfReady()
            }
        }
        onSelectionChanged(selectedEntityViewModel(editorID: selectedEditorID, model: model))
        return loadResult
    }

    func disconnect() {
        liveSceneEdits.reset()
        decalEditing.setEnabled(false)
        meshEditing.close()
        meshEditing.resetAsset()
        endTransformDrag(cancelled: true)
        endSpatialTransform(cancelled: true)
        terrainEditing.meshControlsTask?.cancel()
        terrainEditing.meshControlsTask = nil
        terrainEditing.meshControlsGeneration = UUID()
        presentationPauseTask?.cancel()
        presentationPauseTask = nil
        endTerrainStroke(cancelled: true)
        sceneLoadGeneration += 1
        loadedSceneAwaitingPresentation = nil
        sceneLoadTask?.cancel()
        sceneLoadTask = nil
        onSceneLoadingChanged = nil
        onSceneLoadingProgress = nil
        onSceneLoaded = nil
        isImmersive = false
        lastPinchScale = nil
        cancelTransformInspectorUpdate()
        for entityID in depthGridEntityIDs {
            world?.removeEntity(entityID, recursively: true)
        }
        depthGridEntityIDs.removeAll()
        world = nil
        csgPreview.clear()
        csgTargets.removeAll()
        terrainEditing.meshPoseQueue.cancel()
        sceneApplication = nil
        presentedGizmo = nil
        cameraEntityID = nil
        sceneEnvironmentCameraID = nil
        entitiesByEditorID.removeAll()
        editorIDsByEntityID.removeAll()
        pressedKeys.removeAll()
        lastMousePosition = nil
        mouseDownPosition = nil
        transformDrag = nil
        isTwoDPanning = false
        isThreeDRotating = false
        lastTouchPosition = nil
        touchDownPosition = nil
        hoveredGizmoHandle = nil
        onSelectEntity = nil
        onAnnotateEntity = nil
        onCancelAnnotation = nil
        isAnnotating = false
        annotationEntityIDs = []
        onSelectionChanged = nil
        onLocomotionInspectorChanged = nil
        onTransformChanged = nil
        onDocumentContentChanged = nil
    }

    func attachSceneWorld(_ world: World, loadResult: EditorSceneRuntimeLoadResult) {
        self.world = world
        if let model = sceneModel { liveSceneEdits.install(model, result: loadResult) }
        self.entitiesByEditorID = loadResult.entitiesByEditorID
        self.editorIDsByEntityID = loadResult.editorIDsByEntityID
        csgTargets = loadResult.csgTargets
        csgPreview.refresh(sceneModel, viewport: self)
        csgPreview.restore(in: self)
        refreshSceneEnvironmentCamera(in: world)
        cameraEntityID = isImmersive ? nil : findCameraEntity(in: world)?.id
        if !isImmersive { applyCamera() }
        if terrainEditing.isEnabled { refreshMeshTerrainControls() }
        refreshLocomotionInspector()
    }

    @discardableResult
    func reloadSceneRuntimeIfReady(refreshesResources: Bool = false) -> EditorSceneRuntimeLoadResult? {
        guard let world, let model = sceneModel else {
            return nil
        }
        liveSceneEdits.reset()
        let previousLoad = sceneLoadTask
        previousLoad?.cancel()
        sceneLoadGeneration += 1
        loadedSceneAwaitingPresentation = nil
        let generation = sceneLoadGeneration
        let needsAssets = model.entities.contains {
            $0.components[EditorBuiltInComponentType.model3DSource] != nil
                || $0.components[EditorBuiltInComponentType.spineSource] != nil
                || $0.components[EditorBuiltInComponentType.sceneInstance] != nil
        }
        // The immersive editor supplies its own world lifecycle rather than a SceneView application.
        guard !isImmersive && (needsAssets || refreshesResources || model.entities.count > 128 || previousLoad != nil) else {
            sceneLoadTask = nil
            onSceneLoadingChanged?(false)
            let result: EditorSceneRuntimeLoadResult
            if world.getResource(EditorSessionSceneAssets.self) != nil, let sceneApplication {
                result = sceneApplication.withExecutionContext { installSceneRuntime(model, in: world) }
            } else {
                result = installSceneRuntime(model, in: world)
            }
            refreshLocomotionInspector()
            onSceneLoaded?(result)
            return result
        }
        onSceneLoadingChanged?(true)
        onSceneLoadingProgress?(EditorSceneLoadingProgress())
        let sourceURL = sceneSourceURL
        let rootURL = sceneResourceRootURL
        let sessionRoot = world.getResource(EditorSessionSceneAssets.self)?.root
        let sessionApplication = sessionRoot == nil ? nil : sceneApplication
        let previous = world.getResource(EditorSceneAssetCache.self) ?? EditorSceneAssetCache()
        sceneLoadTask = Task { @MainActor [weak self, weak world] in
            do {
                let prepare = { @MainActor in
                    try await EditorSessionSceneAssets.$activeRoot.withValue(sessionRoot) {
                        try await EditorSceneAssetCache.prepare(
                            model: model,
                            sourceURL: sourceURL,
                            resourceRootURL: rootURL,
                            reusing: previous,
                            refreshesResources: refreshesResources,
                            onProgress: { [weak self] progress in
                                await self?.reportSceneLoadingProgress(progress, generation: generation)
                            }
                        )
                    }
                }
                let assets: EditorSceneAssetCache
                if let sessionApplication {
                    assets = try await sessionApplication.withExecutionContext(prepare)
                } else {
                    assets = try await prepare()
                }
                // A cancelled install still owns cleanup of the entities it created.
                await previousLoad?.value
                guard !Task.isCancelled, let self, let world, self.sceneLoadGeneration == generation else {
                    return
                }
                let install = { @MainActor @Sendable () async throws -> EditorSceneRuntimeLoadResult? in
                    guard !Task.isCancelled, self.sceneLoadGeneration == generation else {
                        return nil
                    }
                    self.onSceneLoadingProgress?(EditorSceneLoadingProgress(phase: .objects))
                    world.insertResource(assets)
                    return try await self.installSceneRuntimeIncrementally(model, in: world)
                }
                // Keep the editor's frames running while this preview's update and
                // extraction are suspended; its last completed texture stays visible.
                let result: EditorSceneRuntimeLoadResult?
                if let sessionApplication {
                    result = try await sessionApplication.withHostedUpdatesSuspended {
                        try await sessionApplication.withExecutionContext(install)
                    }
                } else if let application = self.sceneApplication {
                    result = try await application.withHostedUpdatesSuspended(install)
                } else {
                    result = try await install()
                }
                guard !Task.isCancelled, self.sceneLoadGeneration == generation, let result else {
                    return
                }
                self.sceneLoadTask = nil
                if self.waitsForLoadedSceneFrame {
                    self.loadedSceneAwaitingPresentation = generation
                } else {
                    self.onSceneLoadingChanged?(false)
                }
                self.refreshLocomotionInspector()
                self.onSceneLoaded?(result)
            } catch is CancellationError {
                // A newer document or a closed viewport owns the next load.
            } catch {
                guard let self, self.sceneLoadGeneration == generation else {
                    return
                }
                self.sceneLoadTask = nil
                self.onSceneLoadingChanged?(false)
                self.refreshLocomotionInspector()
                self.onSceneLoaded?(.emptyWithWarnings([error.localizedDescription]))
            }
        }
        refreshLocomotionInspector()
        return nil
    }

    func loadSceneWorld(
        _ world: World,
        application: AppWorlds? = nil,
        waitsForLoadedSceneFrame: Bool = false,
        onLoadingChanged: @escaping (Bool) -> Void,
        onLoadingProgress: @escaping (EditorSceneLoadingProgress) -> Void = { _ in },
        onLoaded: @escaping (EditorSceneRuntimeLoadResult) -> Void
    ) {
        self.world = world
        sceneApplication = application
        self.waitsForLoadedSceneFrame = waitsForLoadedSceneFrame
        updatePresentationPause()
        onSceneLoadingChanged = onLoadingChanged
        onSceneLoadingProgress = onLoadingProgress
        onSceneLoaded = onLoaded
        _ = reloadSceneRuntimeIfReady()
    }

    /// Captures readiness for the scene used by this frame. Older in-flight frames may still be published.
    func prepareLoadedScenePresentation() -> (@MainActor () -> Void)? {
        guard let generation = loadedSceneAwaitingPresentation else {
            return nil
        }
        return { [weak self] in
            guard let self, self.loadedSceneAwaitingPresentation == generation else {
                return
            }
            self.loadedSceneAwaitingPresentation = nil
            self.onSceneLoadingChanged?(false)
        }
    }

    private func reportSceneLoadingProgress(_ progress: EditorSceneLoadingProgress, generation: Int) {
        guard !Task.isCancelled, sceneLoadGeneration == generation else {
            return
        }
        onSceneLoadingProgress?(progress)
    }

    /// Keep one prepared edit world while its pane shows code. A scoped hosted
    /// suspension also survives native window deactivation/reactivation; explicit
    /// scene installation serializes with it and resumes on return to the tab.
    func setPresentationActive(_ active: Bool) {
        guard active != isPresentationActive else {
            return
        }
        isPresentationActive = active
        invalidatePreviewFrame()
        if !active {
            endTerrainStroke(cancelled: true)
            endTransformDrag(cancelled: true)
            pressedKeys.removeAll()
            isTwoDPanning = false
            isThreeDRotating = false
            lastMousePosition = nil
            lastTouchPosition = nil
            touchDownPosition = nil
            lastPinchScale = nil
        }
        updatePresentationPause()
    }

    private func updatePresentationPause() {
        presentationPauseTask?.cancel()
        presentationPauseTask = nil
        guard !isPresentationActive, let application = sceneApplication else {
            return
        }
        let terrainTask = terrainEditing.sourceTask
        presentationPauseTask = Task { @MainActor [weak self, weak application] in
            await terrainTask?.value
            guard !Task.isCancelled, let self, !self.isPresentationActive, self.sceneApplication === application,
                  let application else {
                return
            }
            try? await application.withHostedUpdatesSuspended {
                while !Task.isCancelled { try await Task.sleep(for: .seconds(3_600)) }
            }
        }
    }

    deinit { presentationPauseTask?.cancel() }

    private func installSceneRuntime(_ model: EditorSceneModel, in world: World) -> EditorSceneRuntimeLoadResult {
        let previousEntityIDs = Set(entitiesByEditorID.values)
        entitiesByEditorID.removeAll()
        editorIDsByEntityID.removeAll()
        transformDrag = nil

        for entityID in previousEntityIDs {
            guard entityID != cameraEntityID else {
                continue
            }
            world.removeEntity(entityID, recursively: true)
        }
        world.flush()

        let result = EditorSessionSceneAssets.$activeRoot.withValue(world.getResource(EditorSessionSceneAssets.self)?.root) {
            EditorShaderPreview.$active.withValue(shaderPreview) {
                EditorSceneFileLoader.load(
                    model: model,
                    into: world,
                    loadsScriptableObjects: false,
                    loadsPhysicsBodies: isImmersive,
                    sourceURL: sceneSourceURL,
                    resourceRootURL: sceneResourceRootURL
                )
            }
        }
        finishSceneRuntime(result, in: world)
        return result
    }

    private func installSceneRuntimeIncrementally(_ model: EditorSceneModel, in world: World) async throws -> EditorSceneRuntimeLoadResult {
        let previousEntityIDs = Set(entitiesByEditorID.values)
        entitiesByEditorID.removeAll()
        editorIDsByEntityID.removeAll()
        transformDrag = nil
        var batchStart = ContinuousClock.now
        for id in previousEntityIDs where id != cameraEntityID {
            world.removeEntity(id, recursively: true)
            if batchStart.duration(to: .now) >= .milliseconds(8) {
                world.flush()
                await Task.yield()
                batchStart = .now
            }
        }
        world.flush()
        try Task.checkCancellation()
        let result = try await EditorSessionSceneAssets.$activeRoot.withValue(world.getResource(EditorSessionSceneAssets.self)?.root) {
            try await EditorShaderPreview.$active.withValue(shaderPreview) {
                try await EditorSceneFileLoader.loadIncrementally(
                    model: model, into: world, sourceURL: sceneSourceURL, resourceRootURL: sceneResourceRootURL
                )
            }
        }
        if Task.isCancelled {
            for id in result.entitiesByEditorID.values {
                world.removeEntity(id, recursively: true)
                if batchStart.duration(to: .now) >= .milliseconds(8) {
                    world.flush()
                    await Task.yield()
                    batchStart = .now
                }
            }
            world.flush()
            throw CancellationError()
        }
        finishSceneRuntime(result, in: world)
        return result
    }

    private func finishSceneRuntime(_ result: EditorSceneRuntimeLoadResult, in world: World) {
        if let model = sceneModel { liveSceneEdits.install(model, result: result) }
        publishRuntimeMappings(result, in: world)
        refreshSelectedMeshInspector()
    }

    func publishLiveSceneEdit(_ result: EditorSceneRuntimeLoadResult, in world: World, refreshCamera: Bool) {
        publishRuntimeMappings(result, in: world, refreshCamera: refreshCamera)
        if terrainEditing.isEnabled { refreshTerrainSourceControls() }
        refreshLocomotionInspector()
        refreshSelectedMeshInspector()
        onSceneLoaded?(result)
    }

    private func refreshSelectedMeshInspector() {
        guard let model = sceneModel, let selectedEditorID,
              model.entities.first(where: { $0.id == selectedEditorID })?.components[EditorBuiltInComponentType.model3DSource] != nil else {
            return
        }
        onSelectionChanged?(selectedEntityViewModel(editorID: selectedEditorID, model: model))
    }

    private func publishRuntimeMappings(_ result: EditorSceneRuntimeLoadResult, in world: World, refreshCamera: Bool = true) {
        invalidatePreviewFrame()
        entitiesByEditorID = result.entitiesByEditorID
        editorIDsByEntityID = result.editorIDsByEntityID
        csgTargets = result.csgTargets
        csgPreview.refresh(sceneModel, viewport: self)
        csgPreview.restore(in: self)
        guard refreshCamera else {
            return
        }
        refreshSceneEnvironmentCamera(in: world)
        cameraEntityID = isImmersive ? nil : findCameraEntity(in: world)?.id
        if !isImmersive { applyCamera() }
    }

    func setDisplayMode(_ mode: EditorSceneViewportDisplayMode) {
        lastPinchScale = nil
        guard mode != displayMode else {
            return
        }

        endTransformDrag(cancelled: true)
        hoveredGizmoHandle = nil
        displayMode = mode
        if mode == .twoD { setMeshEditing(false) }
        endTerrainStroke(cancelled: true)
        terrainEditing.hover = nil
        if let world {
            EditorSceneViewportDepthGrid.setVisibility(mode == .threeD, entityIDs: depthGridEntityIDs, in: world)
        }
        lastMousePosition = nil
        isTwoDPanning = false
        isThreeDRotating = false
        applyCamera()
    }

    func setActiveTool(_ tool: EditorSceneViewportTool) {
        guard tool != activeTool else {
            return
        }
        endTransformDrag(cancelled: true)
        hoveredGizmoHandle = nil
        activeTool = tool
    }

    func setAnnotationMode(_ enabled: Bool) {
        guard isAnnotating != enabled else {
            return
        }
        endTransformDrag(cancelled: true)
        if enabled {
            decalEditing.setEnabled(false)
            setTerrainEditing(false)
            setMeshEditing(false)
        }
        hoveredGizmoHandle = nil
        isAnnotating = enabled
    }

    func completeSelection(at point: Point) {
        let id = displayMode == .twoD ? pick2D(at: point) : pick3D(at: point)
        if isAnnotating {
            if let id { onAnnotateEntity?(id) }
        } else {
            onSelectEntity?(id)
        }
    }

    func setViewportSize(_ size: Size) {
        guard size.width > 0 && size.height > 0 && size != viewportSize else {
            return
        }

        viewportSize = size
        applyCamera()
    }

    func update(deltaTime: Float) -> Bool {
        var didChange = advancePerspectiveTransition(deltaTime: deltaTime)
        if updateTerrainStroke(deltaTime: deltaTime) { didChange = true }
        if depthGridEntityIDs.isEmpty, let world, unsafe RenderEngine.shared != nil {
            depthGridEntityIDs = EditorSceneViewportDepthGrid.install(in: world, isVisible: displayMode == .threeD)
            didChange = !depthGridEntityIDs.isEmpty || didChange
        }
        // SceneView creates its camera after the scene-loading callback. Bind it
        // on the first update where it exists, even if the user has not moved.
        if cameraEntityID == nil, cameraEntity() != nil {
            didChange = true
        }

        if displayMode == .threeD, transformDrag == nil {
            let movement = movementVector()
            if movement.squaredLength > 0 {
                let speedMultiplier: Float = pressedKeys.contains(.shift) ? 4 : 1
                let speed = deltaTime * 8 * speedMultiplier
                threeDPosition += movement.normalized * speed
                didChange = true
            }
        }

        if didChange {
            applyCamera()
        }
        return didChange
    }

    var perspectiveTransitionProgress: Float {
        perspectiveBlend
    }

    var isPerspectiveTransitionActive: Bool {
        displayMode == .threeD ? perspectiveBlend < 1 : perspectiveBlend > 0
    }

    var isCameraOrbiting: Bool {
        displayMode == .threeD && isThreeDRotating && transformDrag == nil
    }

    func handleInput(
        _ event: any InputEvent,
        allowsToolShortcuts: Bool = true,
        onSelectTool: ((EditorSceneViewportTool) -> Void)? = nil
    ) -> Bool {
        switch event {
        case let pinchEvent as PinchEvent:
            return handlePinchEvent(pinchEvent)
        case let keyEvent as KeyEvent:
            if allowsToolShortcuts, let tool = toolShortcut(for: keyEvent) {
                if let onSelectTool {
                    onSelectTool(tool)
                } else {
                    setActiveTool(tool)
                }
                return true
            }
            return handleKeyEvent(keyEvent)
        case let mouseEvent as MouseEvent:
            let handled = handleMouseEvent(mouseEvent)
            if isTwoDPanning || isThreeDRotating || transformDrag != nil {
                UIWindowManager.shared?.setCursorShape(.move)
            } else if mouseEvent.phase == .ended || mouseEvent.phase == .cancelled {
                UIWindowManager.shared?.setCursorShape(.arrow)
            }
            return handled
        case let touchEvent as TouchEvent:
            return handleTouchEvent(touchEvent)
        default:
            return false
        }
    }

    func drawGrid(in context: inout UIGraphicsContext, size: Size, theme: Theme) {
        drawTerrainBrush(in: &context, size: size, theme: theme)
        let blend = smoothPerspectiveBlend
        if blend < 1 {
            draw2DGrid(in: &context, size: size, theme: theme, opacity: 1 - blend)
        }
        if blend > 0, blend < 1 {
            draw3DGrid(in: &context, size: size, theme: theme, opacity: blend)
        }
    }

    @discardableResult
    func drawGizmos(in context: inout UIGraphicsContext, size: Size, theme: Theme) -> EditorTransformGizmo? {
        let camera = cameraState(for: size)
        let viewProjection = camera.projection.makeClipView() * camera.transform.matrix.inverse
        drawDecalGuide(in: &context, viewProjection: viewProjection, size: size, theme: theme)
        drawMeshPlacementGuide(in: &context, viewProjection: viewProjection, size: size, theme: theme)
        drawMeshCollisionOverlay(in: &context, viewProjection: viewProjection, size: size, theme: theme)
        if let world, !isPerspectiveTransitionActive {
            EditorSceneViewportCameraGizmo.draw(
                in: &context,
                world: world,
                editorIDsByEntityID: editorIDsByEntityID,
                viewportModel: self,
                size: size,
                theme: theme
            )
        }

        guard sceneModel != nil else {
            context.commitDraw()
            drawEntityGizmoIcons(in: &context, viewProjection: viewProjection, size: size, theme: theme)
            return nil
        }

        if showsEntityMarkers {
            let selectedPoint = selectedEditorID.flatMap { gizmoWorldMatrix(for: $0) }
                .flatMap { project($0.origin, viewProjection: viewProjection, size: size) }
            for case let marker? in markerPositions {
                let isSelected = marker.id == selectedEditorID
                guard
                    let point = isSelected ? selectedPoint : project(marker.position, viewProjection: viewProjection, size: size)
                else {
                    continue
                }
                let radius: Float = isSelected ? 6 : 4
                guard point.x >= -radius, point.x <= size.width + radius,
                      point.y >= -radius, point.y <= size.height + radius else { continue }
                drawViewportMarker(
                    at: point,
                    radius: radius,
                    color: isSelected ? theme.editorColors.purple : theme.editorColors.blue.opacity(0.72),
                    in: &context
                )
            }
        }
        for id in annotationEntityIDs {
            guard let matrix = gizmoWorldMatrix(for: id), let point = project(matrix.origin, viewProjection: viewProjection, size: size) else { continue }
            drawViewportMarker(at: point, radius: 10, color: theme.editorColors.blue, in: &context)
        }
        drawSelectedCSGBox(in: &context, viewProjection: viewProjection, size: size, theme: theme)
        // The canvas batches lines and fills separately. Flush guides before drawing opaque markers and handles.
        context.commitDraw()
        drawEntityGizmoIcons(in: &context, viewProjection: viewProjection, size: size, theme: theme)
        let gizmo = transformGizmo(size: size)
        gizmo?.draw(in: &context, highlighted: activeGizmoHandle ?? hoveredGizmoHandle, strokeAppearance: .sceneViewport)
        return gizmo
    }

    private func drawEntityGizmoIcons(in context: inout UIGraphicsContext, viewProjection: Transform3D, size: Size, theme: Theme) {
        guard let world else {
            return
        }
        for icon in EditorGizmoOverlayModel.icons(in: world, editorIDsByEntityID: editorIDsByEntityID) {
            let side = icon.sideLength
            let radius = side * 0.5
            guard let point = project(icon.position, viewProjection: viewProjection, size: size),
                  point.x >= -radius, point.x <= size.width + radius,
                  point.y >= -radius, point.y <= size.height + radius else { continue }
            let rect = Rect(x: point.x - radius, y: point.y - radius, width: side, height: side)
            icon.glyph.draw(in: &context, rect: rect, tint: color(for: icon, theme: theme))
        }
    }

    func uiPreviews(size: Size) -> [EditorSceneUIPreview] {
        guard displayMode == .twoD, !isPerspectiveTransitionActive, let world else {
            return []
        }
        return EditorSceneUIPreview.make(
            world: world,
            editorIDsByEntityID: editorIDsByEntityID,
            viewportModel: self,
            size: size
        )
    }

    private func color(for icon: EditorGizmoOverlayModel.Icon, theme: Theme) -> Color {
        if let color = icon.color {
            return color
        }
        switch icon.kind {
        case .transform:
            return theme.editorColors.blue
        case .light:
            return Color.fromHex(0xFFEFAC)
        case .camera:
            return Color.fromHex(0xF3EDC8)
        case .audio:
            return theme.editorColors.purple
        case .custom:
            return theme.editorColors.text
        }
    }

    func updateSelectedGizmo(_ gizmo: EditorGizmo) {
        guard let selectedEditorID else {
            return
        }

        do {
            sceneContent = try EditorSceneYAMLDocument.upsertGizmo(gizmo, entityID: selectedEditorID, in: sceneContent)
            if let model = EditorSceneFileLoader.model(from: sceneContent) {
                sceneModel = model
                onDocumentContentChanged?(sceneContent)
                onSelectionChanged?(selectedEntityViewModel(editorID: selectedEditorID, model: model))
            }
        } catch {
            assertionFailure(error.localizedDescription)
        }
    }

    var statusSuffix: String {
        switch displayMode {
        case .twoD:
            L10n.text("2D zoom \(formatted(twoDZoom))")
        case .threeD:
            L10n.text("3D fly \(formatted(threeDPosition.x)), \(formatted(threeDPosition.y)), \(formatted(threeDPosition.z))")
        }
    }
}

extension EditorSceneViewportModel {
    private func toolShortcut(for event: KeyEvent) -> EditorSceneViewportTool? {
        guard event.status == .down, !event.isRepeated, event.modifiers.subtracting(.capsLock).isEmpty,
              transformDrag == nil, !isTwoDPanning, !isThreeDRotating, lastPinchScale == nil, lastTouchPosition == nil,
              terrainEditing.stroke == nil, terrainEditing.sourceStroke == nil, !terrainEditing.isSourceBusy,
              !decalEditing.isPlacing else { return nil }
        if displayMode == .threeD, !pressedKeys.isDisjoint(with: [.w, .a, .s, .d, .q, .e]) {
            return nil
        }
        return EditorSceneViewportTool.allCases.first { $0.shortcut == event.keyCode }
    }

    func handleKeyEvent(_ event: KeyEvent) -> Bool {
        switch event.status {
        case .down:
            if event.keyCode == .escape, cancelMeshPlacement() {
                suppressSelectionOnPointerEnd = true
                return true
            }
            if event.keyCode == .space {
                if meshEditing.stroke != nil { suppressSelectionOnPointerEnd = true }
                meshEditing.cancelGesture()
            }
            if decalEditing.isPlacing {
                if event.keyCode == .escape {
                    decalEditing.cancel()
                    return true
                }
                if event.keyCode == .enter {
                    decalEditing.commit(self)
                    return true
                }
            }
            if event.keyCode == .escape, isAnnotating {
                setAnnotationMode(false)
                onCancelAnnotation?()
                return true
            }
            if event.keyCode == .escape, terrainEditing.stroke != nil || terrainEditing.isSourceBusy {
                endTerrainStroke(cancelled: true)
                return true
            }
            if event.keyCode == .escape, transformDrag != nil {
                endTransformDrag(cancelled: true)
                return true
            }
            pressedKeys.insert(event.keyCode)
        case .up:
            pressedKeys.remove(event.keyCode)
        }

        switch event.keyCode {
        case .space,
             .w,
             .a,
             .s,
             .d,
             .q,
             .e,
             .shift:
            return true
        default:
            return false
        }
    }

    func handleMouseEvent(_ event: MouseEvent) -> Bool {
        if event.button == .scrollWheel {
            return terrainEditing.stroke != nil || terrainEditing.sourceStroke != nil || transformDrag != nil || handleScroll(event)
        }
        if decalEditing.isPlacing, displayMode == .threeD, !isThreeDRotating, !pressedKeys.contains(.space),
           event.button == .none || event.button == .left {
            return decalEditing.updatePointer(event, viewport: self)
        }
        if event.phase == .began, event.button == .right || event.button == .middle { meshEditing.cancelGesture() }
        if !isThreeDRotating, !pressedKeys.contains(.space), event.button == .none || event.button == .left,
           handleMeshPointer(
               at: event.mousePosition,
               began: event.phase == .began && event.button == .left,
               ended: event.phase == .ended,
               cancelled: event.phase == .cancelled
           ) {
            return true
        }
        if event.phase == .began, event.button == .right { endTerrainStroke() }
        if terrainEditing.usesBrush, displayMode == .threeD, !isThreeDRotating, event.button != .right,
           !pressedKeys.contains(.space) {
            return handleTerrainPointer(
                at: event.mousePosition,
                began: event.phase == .began && event.button == .left,
                ended: event.phase == .ended,
                cancelled: event.phase == .cancelled
            )
        }
        if event.phase == .changed, !isAnnotating, transformDrag == nil, !isTwoDPanning, !isThreeDRotating {
            let gizmo = interactionGizmo()
            let handle = gizmo.flatMap { $0.hitTest(gizmoPosition(event.mousePosition, size: $0.size)) }
            if handle != hoveredGizmoHandle {
                hoveredGizmoHandle = handle
                return true
            }
        }

        switch displayMode {
        case .twoD:
            return handle2DMouse(event)
        case .threeD:
            return handle3DMouse(event)
        }
    }

    func handle2DMouse(_ event: MouseEvent) -> Bool {
        let wantsPan = event.button == .middle || event.button == .right || (pressedKeys.contains(.space) && event.button == .left)

        switch event.phase {
        case .began:
            suppressSelectionOnPointerEnd = false
            mouseDownPosition = event.mousePosition
            if !pressedKeys.contains(.space), beginTransformDragIfNeeded(at: event.mousePosition, button: event.button) {
                return true
            }
            guard wantsPan else {
                return event.button == .left
            }
            isTwoDPanning = true
            lastMousePosition = event.mousePosition
            return true
        case .changed:
            if updateTransformDrag(to: event.mousePosition) {
                return true
            }
            guard isTwoDPanning, let lastMousePosition else {
                return false
            }
            pan2D(byScreenDelta: event.mousePosition - lastMousePosition)
            self.lastMousePosition = event.mousePosition
            return true
        case .ended,
             .cancelled:
            defer {
                isTwoDPanning = false
                lastMousePosition = nil
                mouseDownPosition = nil
                endTransformDrag(cancelled: event.phase == .cancelled)
                suppressSelectionOnPointerEnd = false
            }
            if suppressSelectionOnPointerEnd {
                return true
            }
            if transformDrag != nil {
                if event.phase == .ended {
                    _ = updateTransformDrag(to: event.mousePosition)
                }
                return true
            }
            guard event.phase == .ended, !isTwoDPanning, event.button == .left, isClickEnd(at: event.mousePosition) else {
                return isTwoDPanning
            }
            completeSelection(at: event.mousePosition)
            return true
        }
    }

    func handle3DMouse(_ event: MouseEvent) -> Bool {
        switch event.phase {
        case .began:
            suppressSelectionOnPointerEnd = false
            mouseDownPosition = event.mousePosition
            if !pressedKeys.contains(.space), beginTransformDragIfNeeded(at: event.mousePosition, button: event.button) {
                return true
            }
            guard event.button == .right else {
                return event.button == .left
            }
            isThreeDRotating = true
            lastMousePosition = event.mousePosition
            return true
        case .changed:
            if updateTransformDrag(to: event.mousePosition) {
                return true
            }
            guard isThreeDRotating, let lastMousePosition else {
                return false
            }
            rotate3D(by: event.mousePosition - lastMousePosition)
            self.lastMousePosition = event.mousePosition
            return true
        case .ended,
             .cancelled:
            defer {
                isThreeDRotating = false
                lastMousePosition = nil
                mouseDownPosition = nil
                endTransformDrag(cancelled: event.phase == .cancelled)
                suppressSelectionOnPointerEnd = false
            }
            if suppressSelectionOnPointerEnd {
                return true
            }
            if transformDrag != nil {
                if event.phase == .ended {
                    _ = updateTransformDrag(to: event.mousePosition)
                }
                return true
            }
            guard event.phase == .ended, !isThreeDRotating, event.button == .left, isClickEnd(at: event.mousePosition) else {
                return isThreeDRotating
            }
            completeSelection(at: event.mousePosition)
            return true
        }
    }

    func isClickEnd(at position: Point) -> Bool {
        guard let mouseDownPosition else {
            return true
        }
        return Vector2(position.x - mouseDownPosition.x, position.y - mouseDownPosition.y).squaredLength < 16
    }

    func beginTransformDragIfNeeded(at position: Point, button: MouseButton) -> Bool {
        guard
            !isAnnotating,
            button == .left,
            let selectedEditorID,
            let entity = sceneModel?.entities.first(where: { $0.id == selectedEditorID }),
            let payload = entity.components[EditorBuiltInComponentType.transform],
            let transform = try? EditorComponentPayloadDecoder.decode(Transform.self, payload: payload) as? Transform,
            let gizmo = interactionGizmo(), let handle = gizmo.hitTest(gizmoPosition(position, size: gizmo.size))
        else {
            return false
        }
        guard beginMeshTerrainDrag(editorID: selectedEditorID, payload: payload, pose: transform) else {
            return false
        }
        transformDrag = TransformDrag(
            editorID: selectedEditorID,
            startContent: sceneContent,
            startPayload: payload,
            interaction: EditorTransformGizmo.Drag(gizmo: gizmo, handle: handle, start: gizmoPosition(position, size: gizmo.size), transform: transform)
        )
        hoveredGizmoHandle = handle
        return true
    }

    func updateTransformDrag(to position: Point) -> Bool {
        guard var drag = transformDrag else {
            return false
        }
        var transform = drag.interaction.updated(at: gizmoPosition(position, size: drag.interaction.gizmo.size))
        if csgPreview.snapsToGrid, drag.interaction.gizmo.tool == .translate,
            sceneModel?.entities.contains(where: { $0.id == drag.editorID && $0.components[EditorCSGScene.boxType] != nil }) == true {
            let start = drag.interaction.transform.position
            let position = transform.position
            transform.position = Vector3(
                position.x == start.x ? start.x : (position.x * 4).rounded() / 4,
                position.y == start.y ? start.y : (position.y * 4).rounded() / 4,
                position.z == start.z ? start.z : (position.z * 4).rounded() / 4
            )
        }
        transformDrag = drag
        var payload = drag.startPayload
        if transform != drag.interaction.transform {
            switch drag.interaction.gizmo.tool {
            case .translate:
                payload["position"] = .array([transform.position.x, transform.position.y, transform.position.z].map { .double(Double($0)) })
            case .scale:
                payload["scale"] = .array([transform.scale.x, transform.scale.y, transform.scale.z].map { .double(Double($0)) })
            case .rotate:
                payload["rotation"] = .array([transform.rotation.x, transform.rotation.y, transform.rotation.z, transform.rotation.w].map { .double(Double($0)) })
            case .select: break
            }
        }
        applyTransformPayload(payload, editorID: drag.editorID)
        return true
    }

    func applyMeshTerrainInspectorField(_ field: EditorComponentField, value: String) -> Bool {
        guard let editorID = selectedEditorID, let model = sceneModel,
            let entity = model.entities.first(where: { $0.id == editorID }) else { return false }
        let binding = entity.components[String(reflecting: MeshTerrain3DBinding.self)]
        guard (binding != nil && binding?["enabled"] != .bool(false)) || !meshTerrainBoundDescendants(of: editorID, in: model).isEmpty else {
            return false
        }
        guard !terrainEditing.isSourceBusy, let initial = entity.components[EditorBuiltInComponentType.transform],
            let initialPose = try? EditorComponentPayloadDecoder.decode(Transform.self, payload: initial) as? Transform else { return true }
        var payload = initial
        field.write(value, to: &payload)
        guard let pose = try? EditorComponentPayloadDecoder.decode(Transform.self, payload: payload) as? Transform,
            pose != initialPose else { return true }
        guard beginMeshTerrainDrag(editorID: editorID, payload: initial, pose: initialPose),
            terrainEditing.meshDragSession != nil || terrainEditing.meshGroupDrag != nil else {
            terrainEditing.sourceFailure = "Terrain is not ready. Select a terrain and wait for it to load."
            return true
        }
        applyTransformPayload(payload, editorID: editorID)
        cancelTransformInspectorUpdate()
        if let group = terrainEditing.meshGroupDrag {
            finishMeshTerrainGroupDrag(group, cancelled: false)
        } else if let session = terrainEditing.meshDragSession {
            finishMeshTerrainDrag(session, cancelled: false)
        }
        return true
    }

    private func applyTransformPayload(_ payload: EditorComponentPayload, editorID: String) {
        // A transform sample cannot change entity order, parenting or placement payloads.
        // Update the backing model in place so the rest of the scene stays shared.
        guard let index = entityIndices[editorID],
              storedScene?.entities[index].components[EditorBuiltInComponentType.transform] != payload else {
                  return
              }
        storedScene?.entities[index].components[EditorBuiltInComponentType.transform] = payload
        guard let entity = storedScene?.entities[index] else {
            return
        }
        markerPositions[index] = Self.marker(for: entity)
        invalidatePreviewMatrices(under: editorID)
        if editorID == selectedEditorID { decalEditing.sync(ownerID: selectedEditorID, model: sceneModel) }
        if entity.components[EditorCSGScene.boxType] != nil, let parent = entity.parent {
            csgPreview.refresh(sceneModel, viewport: self, changingGroup: parent)
        }
        syncRuntimeTransform(editorID: editorID, payload: payload)
        onTransformChanged?(editorID, payload)
        scheduleTransformInspectorUpdate(editorID: editorID)
    }

    private func scheduleTransformInspectorUpdate(editorID: String) {
        cancelTransformInspectorUpdate()
        transformInspectorUpdateTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
            guard
                !Task.isCancelled, let self, self.selectedEditorID == editorID,
                let model = self.sceneModel
            else {
                return
            }
            self.transformInspectorUpdateTask = nil
            self.onSelectionChanged?(self.selectedEntityViewModel(editorID: editorID, model: model))
        }
    }

    private func cancelTransformInspectorUpdate() {
        transformInspectorUpdateTask?.cancel()
        transformInspectorUpdateTask = nil
    }

    func endTransformDrag(cancelled: Bool = false) {
        let drag = transformDrag
        transformDrag = nil
        hoveredGizmoHandle = nil
        guard let drag else {
            return
        }
        if let group = terrainEditing.meshGroupDrag, group.editorID == drag.editorID {
            if cancelled { suppressSelectionOnPointerEnd = true }
            cancelTransformInspectorUpdate()
            finishMeshTerrainGroupDrag(group, cancelled: cancelled)
            return
        }
        if let session = terrainEditing.meshDragSession, session.sourceEditorID == drag.editorID {
            let unchanged = sceneModel?.entities.first(where: { $0.id == drag.editorID })?.components[EditorBuiltInComponentType.transform] == drag.startPayload
            if cancelled || unchanged {
                suppressSelectionOnPointerEnd = true
                cancelTransformInspectorUpdate()
            }
            finishMeshTerrainDrag(session, cancelled: cancelled || unchanged)
            return
        }
        if cancelled {
            suppressSelectionOnPointerEnd = true
            applyTransformPayload(drag.startPayload, editorID: drag.editorID)
            cancelTransformInspectorUpdate()
            sceneContent = drag.startContent
            if let model = sceneModel {
                onSelectionChanged?(selectedEntityViewModel(editorID: drag.editorID, model: model))
            }
        } else if let model = sceneModel,
                  let entity = model.entities.first(where: { $0.id == drag.editorID }),
                  entity.components[EditorBuiltInComponentType.transform] != drag.startPayload,
                  let content = try? model.encodedYAML() {
            // Commit once on release so Save and Undo see the latest transform immediately.
            sceneContent = content
            onDocumentContentChanged?(content)
        }
    }

    func syncRuntimeTransform(editorID: String, payload: EditorComponentPayload) {
        invalidatePreviewFrame()
        if terrainEditing.meshGroupDrag?.editorID == editorID {
            return
        }
        guard
            let runtimeID = entitiesByEditorID[editorID],
            let entity = world?.getEntityByID(runtimeID),
            let transform = try? EditorComponentPayloadDecoder.decode(Transform.self, payload: payload) as? Transform
        else {
            return
        }
        if entity.components[MeshTerrain3DBinding.self]?.enabled == true, let context = terrainSourceContext {
            let prepared = terrainEditing.meshDragSession?.sourceEditorID == editorID ? terrainEditing.meshDragSession?.ready : nil
            if !terrainEditing.meshPoseQueue.propose(transform, for: entity, application: context.application, prepared: prepared) {
                terrainEditing.sourceStatus = "Mesh Terrain could not be updated."
                terrainEditing.sourceFailure = "Too many terrain sources are waiting for a pose update."
            }
        } else {
            entity.components += transform
            liveSceneEdits.noteTransform(payload, of: editorID)
        }
    }

    func previewInspectorTransform(_ field: EditorComponentField, axis: Int, value: String?, editorID: String) {
        guard transformDrag == nil, spatialEdit == nil,
              let entity = runtimeEntity(for: editorID),
              let authored = sceneModel?.entities.first(where: { $0.id == editorID })?.components[EditorBuiltInComponentType.transform] else { return }
        var payload = authored
        if let value {
            guard editorID == selectedEditorID else {
                return
            }
            var parts = field.displayValue(in: authored).split(separator: ",").map(String.init)
            guard parts.indices.contains(axis) else {
                return
            }
            parts[axis] = value
            field.write(parts.joined(separator: ", "), to: &payload)
        }
        if let transform = try? EditorComponentPayloadDecoder.decode(Transform.self, payload: payload) as? Transform {
            // Leave the installed authored record and document history at the committed value.
            invalidatePreviewFrame()
            entity.components += transform
        }
    }

    func vector(_ value: EditorSceneValue?, count: Int, defaultValues: [Double]) -> [Double] {
        guard case let .array(values)? = value else {
            return Array(defaultValues.prefix(count))
        }
        var result = values.map { $0.doubleValue ?? 0 }
        if result.count < count {
            result.append(contentsOf: defaultValues.dropFirst(result.count).prefix(count - result.count))
        }
        return Array(result.prefix(count))
    }

    func handleScroll(_ event: MouseEvent) -> Bool {
        switch displayMode {
        case .twoD:
            if event.hasPreciseScrollingDeltas {
                if event.modifierKeys.contains(.main) || event.modifierKeys.contains(.control) {
                    zoom2D(by: event.scrollDelta.y)
                } else {
                    pan2D(byScreenDelta: Vector2(event.scrollDelta.x, event.scrollDelta.y) * 72)
                }
            } else {
                pan2D(byScreenDelta: Vector2(event.scrollDelta.x * 72, 0))
                zoom2D(by: event.scrollDelta.y)
            }
        case .threeD:
            let speedMultiplier: Float = event.modifierKeys.contains(.shift) ? 4 : 1
            threeDPosition += front3D * event.scrollDelta.y * speedMultiplier
            applyCamera()
        }

        return true
    }

    func handleTouchEvent(_ event: TouchEvent) -> Bool {
        guard lastPinchScale == nil else {
            return true
        }
        if handleMeshTouch(event) {
            return true
        }
        if terrainEditing.usesBrush, displayMode == .threeD {
            return handleTerrainPointer(
                at: event.location,
                began: event.phase == .began,
                ended: event.phase == .ended,
                cancelled: event.phase == .cancelled
            )
        }
        switch event.phase {
        case .began:
            suppressSelectionOnPointerEnd = false
            touchDownPosition = event.location
            lastTouchPosition = event.location
            _ = beginTransformDragIfNeeded(at: event.location, button: .left)
            return true
        case .moved:
            if updateTransformDrag(to: event.location) {
                return true
            }
            guard let lastTouchPosition else {
                return false
            }

            let delta = event.location - lastTouchPosition
            switch displayMode {
            case .twoD:
                pan2D(byScreenDelta: delta)
            case .threeD:
                rotate3D(by: delta)
            }
            self.lastTouchPosition = event.location
            return true
        case .ended,
             .cancelled:
            if transformDrag != nil {
                if event.phase == .ended {
                    _ = updateTransformDrag(to: event.location)
                }
                endTransformDrag(cancelled: event.phase == .cancelled)
            } else if !suppressSelectionOnPointerEnd, event.phase == .ended, let touchDownPosition, (event.location - touchDownPosition).squaredLength < 16 {
                completeSelection(at: event.location)
            }
            lastTouchPosition = nil
            touchDownPosition = nil
            suppressSelectionOnPointerEnd = false
            return true
        }
    }

    func handlePinchEvent(_ event: PinchEvent) -> Bool {
        guard event.scale.isFinite, event.scale > 0 else {
            return false
        }
        if event.phase == .began {
            meshEditing.cancelGesture()
            endTerrainStroke(cancelled: true)
            endTransformDrag(cancelled: true)
            lastTouchPosition = nil
            touchDownPosition = nil
            suppressSelectionOnPointerEnd = true
            lastPinchScale = 1
        }
        guard let previousScale = lastPinchScale else {
            return false
        }
        if event.phase != .cancelled {
            let factor = event.scale / previousScale
            switch displayMode {
            case .twoD:
                let offset = Vector2(event.location.x - viewportSize.width * 0.5, viewportSize.height * 0.5 - event.location.y)
                let worldAnchor = twoDCenter + offset / twoDZoom
                twoDZoom = min(Self.maximumTwoDZoom, max(0.08, twoDZoom * factor))
                twoDCenter = worldAnchor - offset / twoDZoom
            case .threeD:
                threeDPosition += front3D * ((factor - 1) * 10)
            }
            applyCamera()
        }
        lastPinchScale = event.phase == .ended || event.phase == .cancelled ? nil : event.scale
        return true
    }

    func pan2D(byScreenDelta delta: Vector2) {
        twoDCenter.x -= delta.x / twoDZoom
        twoDCenter.y += delta.y / twoDZoom
        applyCamera()
    }

    func zoom2D(by delta: Float) {
        let factor = pow(Float(1.12), delta)
        twoDZoom = min(Self.maximumTwoDZoom, max(0.08, twoDZoom * factor))
        applyCamera()
    }

    func rotate3D(by delta: Vector2) {
        threeDYaw += delta.x * 0.008
        threeDPitch = min(1.45, max(-1.45, threeDPitch - delta.y * 0.008))
        applyCamera()
    }

    func advancePerspectiveTransition(deltaTime: Float) -> Bool {
        let target: Float = displayMode == .threeD ? 1 : 0
        guard perspectiveBlend != target else {
            return false
        }

        let step = max(0, deltaTime) / 0.5
        if target > perspectiveBlend {
            perspectiveBlend = min(target, perspectiveBlend + step)
        } else {
            perspectiveBlend = max(target, perspectiveBlend - step)
        }
        return true
    }

    var smoothPerspectiveBlend: Float {
        let value = min(max(perspectiveBlend, 0), 1)
        return value * value * (3 - 2 * value)
    }

    func movementVector() -> Vector3 {
        var movement = Vector3.zero
        let front = front3D
        let right = right3D

        if pressedKeys.contains(.w) {
            movement += front
        }
        if pressedKeys.contains(.s) {
            movement -= front
        }
        if pressedKeys.contains(.d) {
            movement += right
        }
        if pressedKeys.contains(.a) {
            movement -= right
        }
        if pressedKeys.contains(.e) {
            movement += .up
        }
        if pressedKeys.contains(.q) {
            movement -= .up
        }

        return movement
    }

    var front3D: Vector3 {
        Vector3(
            Math.sin(threeDYaw) * Math.cos(threeDPitch),
            Math.sin(threeDPitch),
            Math.cos(threeDYaw) * Math.cos(threeDPitch)
        )
        .normalized
    }

    var right3D: Vector3 {
        Vector3(Math.cos(threeDYaw), 0, -Math.sin(threeDYaw)).normalized
    }

    var up3D: Vector3 {
        front3D.cross(right3D).normalized
    }

    func applyCamera() {
        invalidatePreviewFrame()
        guard !isImmersive else {
            return
        }
        guard let cameraEntity = cameraEntity() else {
            return
        }

        guard
            var camera = cameraEntity.components[Camera.self],
            var transform = cameraEntity.components[Transform.self]
        else {
            return
        }

        if let shot = cinematicShot, let world, let id = entitiesByEditorID[shot.camera],
           let owner = world.getEntityByID(id), var source = owner.components[Camera.self], var pose = owner.components[Transform.self] {
            if let key = shot.pose {
                pose.position = key.position
                pose.rotation = key.rotation.normalized
                if let fov = key.fieldOfView { source.fieldOfViewDegrees = fov }
            }
            if let parent = sceneModel?.entities.first(where: { $0.id == shot.camera })?.parent,
               let matrix = previewMatrix(for: parent) { pose = Transform(matrix: matrix * pose.matrix) }
            source.projection.updateView(width: max(1, viewportSize.width), height: max(1, viewportSize.height))
            camera.projection = source.projection
            camera.backgroundColor = source.backgroundColor
            camera.clearFlags = source.clearFlags
            try? camera.setPostEffect(source.postEffect)
            cameraEntity.components += camera
            cameraEntity.components += pose
            let graph: RenderGraph.Label = source.fieldOfViewDegrees > 0 ? .main3D : .main2D
            cameraEntity.components += owner.components[CameraRenderGraph.self] ?? CameraRenderGraph(subgraphLabel: graph, inputSlot: "view")
            cameraEntity.components += owner.components[Environment3D.self] ?? Environment3D()
            return
        }
        let state = cameraState(for: viewportSize)
        camera.projection = state.projection
        transform = state.transform
        let sceneCamera = sceneEnvironmentCameraID.flatMap { world?.getEntityByID($0) }
        camera.backgroundColor = sceneCamera?.components[Camera.self]?.backgroundColor ?? Color.fromHex(0x15181D)
        let effect = smoothPerspectiveBlend == 0 ? sceneCamera?.components[Camera.self]?.postEffect : nil
        do {
            try camera.setPostEffect(effect)
        } catch {
            try? camera.setPostEffect(nil)
        }
        cameraEntity.components += CameraRenderGraph(
            subgraphLabel: camera.postEffect == nil ? state.renderGraphLabel : .main2D,
            inputSlot: "view"
        )

        cameraEntity.components += camera
        cameraEntity.components += transform
        // Preview the authored lighting/IBL and quality settings used by Run.
        // Navigation only changes the preview pose; it must not replace lighting
        // with an unrelated default environment or force authored effects on.
        var environment = sceneCamera?.components[Environment3D.self] ?? Environment3D()
        if renderingMode != .shaded { environment.debugView = renderingMode.debugView }
        environment.skybox.isEnabled = environment.skybox.isEnabled && smoothPerspectiveBlend > 0
        environment.screenSpaceReflection.isEnabled = environment.screenSpaceReflection.isEnabled && smoothPerspectiveBlend > 0
        cameraEntity.components += environment
        if let world {
            EditorSceneViewportDepthGrid.centerGrid(at: threeDPosition, entityIDs: depthGridEntityIDs, in: world)
        }
    }

    func updateCinematicPreview(_ preview: EditorCinematicViewModel.Preview?, assets: URL?) throws {
        if cinematicPlaybackID != preview?.playbackID {
            for player in cinematicSound.values { player.stop() }
            cinematicSound.removeAll()
            if cinematicPlaybackID != nil { _ = reloadSceneRuntimeIfReady() }
            cinematicPlaybackID = preview?.playbackID
            cinematicCueTime = nil
        }
        let defaultCamera = sceneModel.flatMap(EditorCinematicSequence.defaultCamera(in:))
        cinematicShot = preview.flatMap { $0.sequence.sample(at: $0.time, fallbackCamera: defaultCamera) }
        applyCamera()
        guard let preview, preview.playbackID != nil, let world else { return }
        let cues = preview.sequence.cues(after: cinematicCueTime, through: preview.time)
        cinematicCueTime = preview.time
        for cue in cues {
            guard let id = entitiesByEditorID[cue.entity], let entity = world.getEntityByID(id) else { continue }
            if cue.kind == .sound {
                guard let assets, let sound = entity.components[AudioSource.self], sound.source.hasPrefix("@res://") else { continue }
                let root = assets.resolvingSymlinksInPath().standardizedFileURL
                let url = root.appendingPathComponent(String(sound.source.dropFirst(7))).resolvingSymlinksInPath().standardizedFileURL
                guard url.path.hasPrefix(root.path + "/") else { throw EditorCinematicSequence.Failure.missingBinding(cue.entity) }
                cinematicSound[cue.entity]?.stop()
                let player = try AudioServer.preparePreview(from: Data(contentsOf: url))
                player.volume = sound.volume
                player.setLoop(sound.loops)
                player.play()
                cinematicSound[cue.entity] = player
            } else {
                try EditorCinematicPlayback.perform(cue, on: entity, in: world)
            }
        }
        if preview.ended {
            for player in cinematicSound.values { player.stop() }
            cinematicSound.removeAll()
        }
    }

    func cameraState(for size: Size) -> CameraState {
        let safeWidth = max(1, size.width)
        let safeHeight = max(1, size.height)
        var orthographic = OrthographicProjection(
            near: -10_000,
            far: 10_000,
            viewportOrigin: Vector2(0.5, 0.5),
            scale: twoDZoom
        )
        orthographic.updateView(width: safeWidth, height: safeHeight)
        var perspective = PerspectiveProjection(
            near: 0.1,
            far: 10_000,
            fieldOfView: .degrees(62),
            aspectRation: safeWidth / safeHeight
        )
        perspective.updateView(width: safeWidth, height: safeHeight)

        // Keep the orthographic editor camera behind the authored XY plane.
        // At z = 0 it sits inside meshes created at the default origin, so
        // their front faces are clipped or back-face culled in the 3D graph.
        let twoDTransform = Transform(position: Vector3(twoDCenter.x, twoDCenter.y, Self.twoDCameraDepth))
        let threeDTransform = Transform(
            matrix: Transform3D(columns: [
                Vector4(right3D, 0),
                Vector4(up3D, 0),
                Vector4(front3D, 0),
                Vector4(threeDPosition, 1),
            ])
        )
        let blend = smoothPerspectiveBlend

        let projection: Projection
        let transform: Transform
        if blend <= 0 {
            projection = .orthographic(orthographic)
            transform = twoDTransform
        } else if blend >= 1 {
            projection = .perspective(perspective)
            transform = threeDTransform
        } else {
            projection = .custom(
                EditorSceneViewportTransitionProjection(
                    matrix: interpolateMatrix(
                        from: orthographic.makeClipView(),
                        to: perspective.makeClipView(),
                        progress: blend
                    )
                )
            )
            transform = interpolateTransform(from: twoDTransform, to: threeDTransform, progress: blend)
        }

        return CameraState(
            projection: projection,
            transform: transform,
            renderGraphLabel: .main3D
        )
    }

    func interpolateMatrix(from start: Transform3D, to end: Transform3D, progress: Float) -> Transform3D {
        Transform3D(
            x: lerp(start.x, end.x, progress),
            y: lerp(start.y, end.y, progress),
            z: lerp(start.z, end.z, progress),
            w: lerp(start.w, end.w, progress)
        )
    }

    func interpolateTransform(from start: Transform, to end: Transform, progress: Float) -> Transform {
        var endRotation = end.rotation
        if start.rotation.dot(endRotation) < 0 {
            endRotation = Quat(x: -endRotation.x, y: -endRotation.y, z: -endRotation.z, w: -endRotation.w)
        }
        let rotation = Quat(
            x: start.rotation.x + (endRotation.x - start.rotation.x) * progress,
            y: start.rotation.y + (endRotation.y - start.rotation.y) * progress,
            z: start.rotation.z + (endRotation.z - start.rotation.z) * progress,
            w: start.rotation.w + (endRotation.w - start.rotation.w) * progress
        )
        .normalized
        return Transform(
            rotation: rotation,
            scale: lerp(start.scale, end.scale, progress),
            position: lerp(start.position, end.position, progress)
        )
    }

    func cameraEntity() -> Entity? {
        guard let world else {
            return nil
        }

        if let cameraEntityID, let entity = world.getEntityByID(cameraEntityID) {
            return entity
        }

        let entity = findCameraEntity(in: world)
        cameraEntityID = entity?.id
        return entity
    }

    func findCameraEntity(in world: World) -> Entity? {
        world.getEntities()
            .first { entity in
                entity.name == "SceneView_Camera"
                    && editorIDsByEntityID[entity.id] == nil
                    && entity.components[Camera.self] != nil
                    && entity.components[Transform.self] != nil
            }
    }

    private func refreshSceneEnvironmentCamera(in world: World) {
        sceneEnvironmentCameraID = entitiesByEditorID.values
            .compactMap { world.getEntityByID($0) }
            .filter { $0.isActive && $0.components[Camera.self]?.isActive == true }
            .max { ($0.components[Camera.self]?.renderOrder ?? 0) < ($1.components[Camera.self]?.renderOrder ?? 0) }?.id
    }
}

extension EditorSceneViewportModel {
    func pick2D(at screenPoint: Point) -> String? {
        guard let world else {
            return nil
        }

        let state = cameraState(for: viewportSize)
        let camera = SpritePickingCamera(
            entityID: cameraEntityID ?? 0,
            viewport: Rect(origin: .zero, size: viewportSize),
            projection: state.projection.makeClipView(),
            worldTransform: state.transform.matrix
        )
        guard let segment = camera.ray(at: screenPoint) else {
            return nil
        }

        return world.getEntities()
            .compactMap { entity -> (editorID: String, sortZ: Float)? in
                guard
                    entity.id != cameraEntityID,
                    let editorID = editorIDsByEntityID[entity.id],
                    entity.isActive,
                    entity.components[Visibility.self] != .hidden,
                    let matrix = EditorPicking.worldMatrix(for: entity)
                else {
                    return nil
                }

                if let sprite = entity.components[Sprite.self] {
                    let candidate = SpritePickingCandidate(entityID: entity.id, sprite: sprite, worldTransform: matrix)
                    guard SpritePicker.hitTest(candidate, ray: segment.ray, maximumDistance: segment.maximumDistance, cameraID: camera.entityID) != nil else {
                        return nil
                    }
                } else {
                    // Keep camera/light/tile-map selection through the existing bounds fallback.
                    guard let distance = EditorPicking.intersectionDistance(ray: segment.ray, matrix: matrix, bounds: entity.components[BoundingComponent.self]),
                          distance <= segment.maximumDistance else {
                        return nil
                    }
                }
                return (editorID, matrix.origin.z)
            }
            .max { lhs, rhs in lhs.sortZ < rhs.sortZ }?
            .editorID
    }

    func decalSurface(at screenPoint: Point) -> EditorMeshPicking.DecalHit? {
        guard let world, Decal3D.isSupported else {
            return nil
        }
        let state = cameraState(for: viewportSize)
        guard let ray = EditorPicking.ray(
            point: screenPoint, viewportSize: viewportSize, cameraTransform: state.transform.matrix, projection: state.projection.makeClipView()
        ) else { return nil }
        return EditorMeshPicking.decalHit(
            ray: ray,
            world: world,
            authoredEntities: entitiesByEditorID,
            editorIDs: editorIDsByEntityID.merging(csgPreview.pickingIDs(in: self), uniquingKeysWith: { first, _ in first }),
            cameraID: cameraEntityID
        )
    }

    func withDecalWorldAccess(_ operation: @MainActor () throws -> Void) async throws {
        guard let sceneApplication else {
            throw Decal3D.PlacementError.unsupportedBackend
        }
        try await sceneApplication.withExecutionContext {
            try await sceneApplication.withWorldAccess(operation)
        }
    }

    func loadDecalImages(_ images: Decal3DImages) async throws -> Decal3D.Appearance {
        guard let sceneApplication else { throw Decal3D.PlacementError.unsupportedBackend }
        return try await sceneApplication.withExecutionContext { try await images.load() }
    }

    func publishDecalEdit(_ content: String) {
        onDocumentContentChanged?(content)
        if let sceneModel {
            onSelectionChanged?(selectedEntityViewModel(editorID: selectedEditorID, model: sceneModel))
        }
    }

    func drawDecalGuide(in context: inout UIGraphicsContext, viewProjection: Transform3D, size: Size, theme: Theme) {
        guard let preview = decalEditing.preview else {
            return
        }
        let half = preview.size * 0.5
        let roll = Decal3D.Projector.surfaceFrame(point: .zero, normal: Vector3(0, 0, 1), rotationDegrees: preview.rotationDegrees) ?? .identity
        let frame = preview.frame * roll
        let points = [
            Vector3(-half.x, -half.y, 0), Vector3(half.x, -half.y, 0),
            Vector3(half.x, half.y, 0), Vector3(-half.x, half.y, 0)
        ].compactMap { point in
            project((frame * Vector4(point, 1)).xyz, viewProjection: viewProjection, size: size)
        }
        guard points.count == 4 else {
            return
        }
        for index in points.indices {
            context.drawLine(start: points[index], end: points[(index + 1) % 4], lineWidth: 2, color: theme.editorColors.blue)
        }
        let top = (points[2] + points[3]) * 0.5
        let center = (points[0] + points[2]) * 0.5
        context.drawLine(start: top, end: center, lineWidth: 1, color: theme.editorColors.blue)
    }

    func pick3D(at screenPoint: Point) -> String? {
        guard let world else {
            return nil
        }

        let state = cameraState(for: viewportSize)
        guard let ray = EditorPicking.ray(
            point: screenPoint,
            viewportSize: viewportSize,
            cameraTransform: state.transform.matrix,
            projection: state.projection.makeClipView()
        ) else {
            return nil
        }

        return EditorMeshPicking.pick(
            ray: ray,
            world: world,
            authoredEntities: entitiesByEditorID,
            editorIDs: editorIDsByEntityID.merging(csgPreview.pickingIDs(in: self), uniquingKeysWith: { first, _ in first }),
            cameraID: cameraEntityID
        )
    }
}

extension EditorSceneViewportModel {
    private func selectEntity(_ editorID: String?) {
        guard selectedEditorID != editorID else {
            return
        }
        cancelTransformInspectorUpdate()
        selectedEditorID = editorID
        guard var model = sceneModel else {
            onSelectionChanged?(nil)
            return
        }

        model.selectEntity(editorID)
        if let content = try? model.encodedYAML(updatingEditorStateIn: sceneContent) {
            sceneContent = content
            sceneModel = model
            onDocumentContentChanged?(content)
        }
        onSelectionChanged?(selectedEntityViewModel(editorID: editorID, model: model))
    }

    func selectedEntityViewModel(
        editorID: String?,
        model: EditorSceneModel
    ) -> EditorInspectorSidebarViewModel.SelectedEntity? {
        guard
            let editorID,
            let entity = model.entities.first(where: { $0.id == editorID })
        else {
            return nil
        }

        let transformFields = transformFields(from: entity)
        let componentNames = entity.components.keys
            .filter {
                $0 != EditorBuiltInComponentType.scriptableComponents && $0 != EditorDecalEditing.componentType
                    && !EditorCSGScene.isAuthoringComponent($0)
            }
            .sorted()
        let isCSGBox = entity.components[EditorCSGScene.boxType] != nil
        let supportsStaticMeshCollision = runtimeEntity(for: editorID)?.components[Model3DSourceState.self]?.supportsStaticMeshCollision == true
        let components = componentNames.map {
            componentSection(typeName: $0, payload: entity.components[$0] ?? [:], isCSGBox: isCSGBox, supportsStaticMeshCollision: supportsStaticMeshCollision)
        }
        let addableComponents = EditorComponentRegistry.addableDescriptors(for: entity)
            .map {
                EditorInspectorSidebarViewModel.AddableComponent(
                    typeName: $0.typeName,
                    displayName: $0.displayName,
                    category: $0.category,
                    description: $0.description
                )
            }
        let gizmo = decodeGizmo(from: entity)
        let scriptableObjects = scriptableObjectSections(from: entity)
        let attachedScriptableIDs = Set(scriptableObjects.map(\.identifier))

        return EditorInspectorSidebarViewModel.SelectedEntity(
            editorID: entity.id,
            name: entity.name,
            componentNames: componentNames,
            transformFields: transformFields,
            components: components,
            addableComponents: addableComponents,
            scriptableObjects: scriptableObjects,
            addableScriptableObjects: scriptableObjectCatalog.filter { !attachedScriptableIDs.contains($0.identifier) },
            gizmo: gizmo,
            hasExplicitGizmo: entity.components[EditorSceneYAMLDocument.editorGizmoComponentName] != nil,
            hasJoinedDescendant: !meshTerrainBoundDescendants(of: editorID, in: model).isEmpty,
            locomotion: locomotionInspectorState(for: entity),
            csg: EditorCSGInspectorSelection(model: model, selected: entity)
        )
    }

    private func refreshLocomotionInspector() {
        guard let onLocomotionInspectorChanged,
              let entity = sceneModel?.entities.first(where: { $0.id == selectedEditorID }),
              let state = locomotionInspectorState(for: entity)
        else {
            return
        }
        onLocomotionInspectorChanged(entity.id, state)
    }

    private func locomotionInspectorState(for entity: EditorSceneEntity) -> EditorLocomotionInspectorState? {
        guard entity.components[EditorBuiltInComponentType.locomotion3D] != nil else {
            return nil
        }
        return EditorLocomotionInspectorState(
            entity: entity,
            owner: runtimeEntity(for: entity.id),
            world: world,
            isLoading: sceneLoadTask != nil,
            sourceURL: sceneSourceURL,
            resourceRootURL: sceneResourceRootURL
        )
    }

    private func scriptableObjectSections(from entity: EditorSceneEntity) -> [EditorInspectorSidebarViewModel.ScriptableObjectSection] {
        guard case let .array(values)? = entity.components[EditorBuiltInComponentType.scriptableComponents]?["scripts"] else {
            return []
        }
        return values.compactMap { value in
            guard
                case let .object(object) = value,
                case let .string(identifier)? = object["type"]
            else {
                return nil
            }
            let descriptor = scriptableObjectCatalog.first { $0.identifier == identifier }
            let payload: EditorComponentPayload =
                if case let .object(payload)? = object["payload"] {
                    payload
                } else {
                    [:]
                }
            let fields: [EditorInspectorSidebarViewModel.ComponentField]
            if let descriptor {
                fields = descriptor.fields.map { field in
                    var editorField = EditorComponentField(key: field.name, label: field.name, kind: field.kind, groupPath: field.groupPath)
                    editorField.defaultValue = field.defaultValue
                    return EditorInspectorSidebarViewModel.ComponentField(
                        typeName: identifier,
                        field: editorField,
                        value: editorField.displayValue(in: payload)
                    )
                }
            } else {
                fields = [
                    EditorInspectorSidebarViewModel.ComponentField(
                        typeName: identifier,
                        field: EditorComponentField(key: "payload", label: "Payload", kind: .readOnly, isEditable: false),
                        value: EditorSceneValue.object(payload).stringValue
                    )
                ]
            }
            return EditorInspectorSidebarViewModel.ScriptableObjectSection(
                identifier: identifier,
                displayName: descriptor?.name ?? identifier,
                fields: fields
            )
        }
    }

    private func componentSection(
        typeName: String, payload: EditorComponentPayload, isCSGBox: Bool, supportsStaticMeshCollision: Bool
    ) -> EditorInspectorSidebarViewModel.ComponentSection {
        let payload =
            [EditorBuiltInComponentType.physicsBody2D, EditorBuiltInComponentType.physicsBody3D].contains(typeName)
            ? EditorComponentRegistry.resolvedPhysicsPayload(payload, is3D: typeName == EditorBuiltInComponentType.physicsBody3D) : payload
        guard let descriptor = EditorComponentRegistry.descriptor(named: typeName) else {
            return EditorInspectorSidebarViewModel.ComponentSection(
                typeName: typeName,
                displayName: shortComponentName(typeName),
                fields: [
                    EditorInspectorSidebarViewModel.ComponentField(
                        typeName: typeName,
                        field: EditorComponentField(key: "payload", label: "Payload", kind: .readOnly, isEditable: false),
                        value: payload.description
                    )
                ],
                canRemove: typeName != EditorBuiltInComponentType.transform
            )
        }

        let graphFields: [EditorComponentField]
        if [EditorBuiltInComponentType.sprite, EditorBuiltInComponentType.mesh3D].contains(typeName) {
            graphFields = EditorShaderGraphFields.parameters(in: payload)
        } else if typeName == EditorBuiltInComponentType.model3DSource {
            graphFields = EditorShaderGraphFields.modelFields(in: payload)
        } else { graphFields = [] }
        let shaderFields: [EditorComponentField]
        if typeName == EditorBuiltInComponentType.sprite || typeName == EditorBuiltInComponentType.camera {
            shaderFields = EditorShaderFields.parameters(in: payload, root: sceneResourceRootURL, camera: typeName == EditorBuiltInComponentType.camera)
        } else {
            shaderFields = []
        }
        let inspectedFields = (descriptor.fields + graphFields + shaderFields).compactMap { field -> EditorComponentField? in
            if typeName == EditorBuiltInComponentType.sprite {
                return EditorSpriteLayoutFields.isVisible(field, in: payload) ? field : nil
            }
            if typeName == EditorBuiltInComponentType.model3DSource {
                return EditorComponentRegistry.modelFieldForInspector(field, in: payload, supportsStaticMeshCollision: supportsStaticMeshCollision)
            }
            if typeName == EditorBuiltInComponentType.globalIlluminationOccluder3D {
                return EditorComponentRegistry.occluderFieldForInspector(field, in: payload)
            }
            return field
        }
        return EditorInspectorSidebarViewModel.ComponentSection(
            typeName: typeName,
            displayName: descriptor.displayName,
            fields: inspectedFields.map { field in
                var displayed = field
                if isCSGBox, typeName == EditorBuiltInComponentType.transform, field.key == "scale" { displayed.label = "CSG Size" }
                return EditorInspectorSidebarViewModel.ComponentField(typeName: typeName, field: displayed, value: field.displayValue(in: payload))
            },
            canRemove: typeName != EditorBuiltInComponentType.transform
        )
    }

    private func transformFields(from entity: EditorSceneEntity) -> [EditorInspectorSidebarViewModel.TransformField] {
        guard
            let payload = entity.components[EditorBuiltInComponentType.transform],
            let descriptor = EditorComponentRegistry.descriptor(named: EditorBuiltInComponentType.transform)
        else {
            return []
        }

        return descriptor.fields.map {
            EditorInspectorSidebarViewModel.TransformField(field: $0, value: $0.displayValue(in: payload))
        }
    }

    private func decodeGizmo(from entity: EditorSceneEntity) -> EditorGizmo? {
        guard let payload = entity.components[EditorSceneYAMLDocument.editorGizmoComponentName] else {
            return nil
        }
        return try? EditorComponentPayloadDecoder.decode(EditorGizmo.self, payload: payload) as? EditorGizmo
    }

    private static func markerPosition(from transformPayload: EditorComponentPayload) -> Vector3? {
        guard case let .array(position)? = transformPayload["position"], position.count >= 2 else {
            return nil
        }

        let world = Vector2(Float(position[0].doubleValue ?? 0), Float(position[1].doubleValue ?? 0))
        let z = position.count > 2 ? Float(position[2].doubleValue ?? 0) : 0
        return Vector3(world.x, world.y, z)
    }

    private func shortComponentName(_ componentName: String) -> String {
        componentName.components(separatedBy: ".").last ?? componentName
    }
}

// Spatial editor integration keeps document serialization and Inspector semantics shared.
extension EditorSceneViewportModel {
    func attachImmersiveWorld(_ world: World, loadResult: EditorSceneRuntimeLoadResult) {
        isImmersive = true
        self.world = world
        if let model = sceneModel { liveSceneEdits.install(model, result: loadResult) }
        entitiesByEditorID = loadResult.entitiesByEditorID
        editorIDsByEntityID = loadResult.editorIDsByEntityID
        cameraEntityID = nil
        sceneEnvironmentCameraID = nil
    }

    func setSpatialTool(_ mode: SpatialManipulationMode) {
        guard let world else {
            return
        }
        world.insertResource(SpatialInteractionSettings(mode: mode))
        if world.getResource(SpatialSelection.self)?.entityID == nil, let selectedEditorID,
           let entity = runtimeEntity(for: selectedEditorID) {
            world.insertResource(SpatialSelection(entityID: entity.id))
        }
    }

    func authoredEditorID(for runtimeID: Entity.ID) -> String? {
        var entity = world?.getEntityByID(runtimeID)
        while let current = entity {
            if let id = editorIDsByEntityID[current.id] {
                return id
            }
            entity = current.parent
        }
        return nil
    }

    func runtimeEntity(for editorID: String) -> Entity? {
        entitiesByEditorID[editorID].flatMap { world?.getEntityByID($0) }
    }

    func selectSpatialEntity(_ editorID: String?) {
        guard selectedEditorID != editorID else {
            return
        }
        endSpatialTransform()
        selectEntity(editorID)
    }

    func beginSpatialTransform(editorID: String) {
        guard spatialEdit == nil, let entity = sceneModel?.entities.first(where: { $0.id == editorID }) else {
            return
        }
        let payload = entity.components[EditorBuiltInComponentType.transform] ?? [:]
        if runtimeEntity(for: editorID)?.components[MeshTerrain3DBinding.self]?.enabled == true || !meshTerrainBoundDescendants(of: editorID).isEmpty {
            guard let pose = try? EditorComponentPayloadDecoder.decode(Transform.self, payload: payload) as? Transform,
                beginMeshTerrainDrag(editorID: editorID, payload: payload, pose: pose) else { return }
        }
        spatialEdit = SpatialEdit(editorID: editorID, startContent: sceneContent, startPayload: payload)
    }

    func updateSpatialTransform(_ transform: Transform, editorID: String) {
        guard spatialEdit?.editorID == editorID else {
            return
        }
        var payload = sceneModel?.entities.first(where: { $0.id == editorID })?.components[EditorBuiltInComponentType.transform] ?? [:]
        payload["position"] = .array([transform.position.x, transform.position.y, transform.position.z].map { .double(Double($0)) })
        payload["rotation"] = .array([transform.rotation.x, transform.rotation.y, transform.rotation.z, transform.rotation.w].map { .double(Double($0)) })
        payload["scale"] = .array([transform.scale.x, transform.scale.y, transform.scale.z].map { .double(Double($0)) })
        applyTransformPayload(payload, editorID: editorID)
    }

    func endSpatialTransform(cancelled: Bool = false) {
        guard let edit = spatialEdit else {
            return
        }
        spatialEdit = nil
        cancelTransformInspectorUpdate()
        if let group = terrainEditing.meshGroupDrag, group.editorID == edit.editorID {
            finishMeshTerrainGroupDrag(group, cancelled: cancelled)
            return
        }
        if let session = terrainEditing.meshDragSession, session.sourceEditorID == edit.editorID {
            let payload = sceneModel?.entities.first(where: { $0.id == edit.editorID })?.components[EditorBuiltInComponentType.transform]
            let pose = try? payload.flatMap { try EditorComponentPayloadDecoder.decode(Transform.self, payload: $0) as? Transform }
            finishMeshTerrainDrag(session, cancelled: cancelled || pose == session.initialPose)
            return
        }
        if cancelled {
            applyTransformPayload(edit.startPayload, editorID: edit.editorID)
            cancelTransformInspectorUpdate()
            sceneContent = edit.startContent
        } else if let model = sceneModel,
                  model.entities.first(where: { $0.id == edit.editorID })?.components[EditorBuiltInComponentType.transform] != edit.startPayload,
                  let content = try? model.encodedYAML() {
            sceneContent = content
            onDocumentContentChanged?(content)
        }
        if let model = sceneModel { onSelectionChanged?(selectedEntityViewModel(editorID: selectedEditorID, model: model)) }
    }

    func cancelActiveMeshTerrainTransform() -> Bool {
        guard terrainEditing.meshDragSession != nil || terrainEditing.meshGroupDrag != nil else {
            return false
        }
        if spatialEdit != nil {
            endSpatialTransform(cancelled: true)
            return true
        }
        if transformDrag != nil {
            endTransformDrag(cancelled: true)
            return true
        }
        return false
    }
}
