@_spi(AdaEngine) import AdaEngine
import Foundation
import Math

extension EditorSceneViewportModel {
    func refreshTerrainSourceControls() {
        terrainEditing.sourceActions = .init(
            create: { [weak self] in self?.createTerrainSource() },
            materials: { [weak self] in self?.configureTerrainMaterials() },
            variation: { [weak self] in self?.configureTerrainMaterials(addRules: false) },
            mesh: { [weak self] in self?.registerTerrainMesh() },
            texture: { [weak self] in self?.registerTerrainTexture() },
            extend: { [weak self] in
                guard let self else {
                    return
                }
                let x = (self.terrainEditing.sourceManifest?.heightRegions.map { Int($0.x) }.max() ?? 0)
                self.performTerrainResourceCommand(.region(.init(x: x, z: 0)))
            },
            generate: { [weak self] in
                guard let self, !self.terrainEditing.isSourceBusy, !self.rejectHeightfieldTool() else {
                    return
                }
                if self.terrainEditing.sourceManifest == nil, self.terrainSourceEntity(for: self.selectedEditorID) == nil {
                    self.createTerrainSource()
                } else {
                    self.performTerrainResourceCommand(.generate(self.terrainEditing.noise))
                }
            },
            join: { [weak self] in self?.joinSelectedMeshTerrain() },
            detach: { [weak self] in self?.detachSelectedMeshTerrain() },
            cancel: { [weak self] in
                guard let self else {
                    return
                }
                if !self.cancelActiveMeshTerrainTransform() { self.cancelUnreleasedTerrainStroke() }
            }
        )
        refreshMeshTerrainControls()
        guard let context = terrainSourceContext else {
            return
        }
        let selection = selectedEditorID
        let payload = terrainSourceEntity(for: selection)?.components[EditorBuiltInComponentType.terrain3DSource]
        let generation = terrainEditing.sourceGeneration
        let authored = payload.flatMap { try? EditorTerrainSourcePayload.decode($0).source }
        @MainActor func resolve(_ path: String?) -> URL? {
            guard let path else { return nil }
            return try? EditorTerrainResource.resolve(path, sourceURL: self.sceneSourceURL, resourceRootURL: context.assetsRoot)
        }
        let authoredURL = resolve(authored)
        // The source component can already point at the next file while the
        // previous surface is still published. Never pair those two resources.
        let changedSource = payload != nil && terrainEditing.sourceManifestURL?.path != authoredURL?.path
        if changedSource {
            terrainEditing.sourceManifest = nil
            terrainEditing.sourceManifestURL = nil
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let metadata = try? await context.application.withWorldAccess { () -> (TerrainManifestAsset?, String?) in
                if let entity = self.terrainSourceEntity(for: selection), let owner = self.runtimeEntity(for: entity.id) {
                    let source = owner.components[Terrain3DSource.self]?.source
                    guard owner.components[Terrain3DSourceStatus.self]?.isReady == true else { return (nil, source) }
                    let manifest = owner.components[MeshTerrain3DSourceResources.self]?.manifest ?? owner.components[Terrain3DSourceSurface.self]?.manifest
                    return (manifest, source)
                }
                let hit = self.selectedTerrainSourceHit(for: selection)
                let source = hit.flatMap { try? EditorTerrainSourcePayload.decode($0.payload).source }
                return (hit?.surface.manifest, source)
            }
            let runtimeURL = resolve(metadata?.1)
            let file = payload == nil ? runtimeURL : authoredURL
            var manifest = !changedSource && file == runtimeURL ? metadata?.0 : nil
            // A runtime swap can briefly have no published surface. Read just the
            // immutable manifest, without clearing the selected palette in the meantime.
            if manifest == nil, let file {
                manifest = try? await Self.readTerrainPalette(at: file)
            }
            guard self.selectedEditorID == selection, self.terrainSourceContext?.application === context.application,
                  self.terrainSourceContext?.assetsRoot == context.assetsRoot, self.terrainEditing.sourceGeneration == generation,
                  self.terrainSourceEntity(for: selection)?.components[EditorBuiltInComponentType.terrain3DSource] == payload else { return }
            self.terrainEditing.sourceManifest = manifest
            self.terrainEditing.sourceManifestURL = manifest == nil ? nil : file
            guard let manifest else { return }
            if let palette = manifest.materials {
                if !palette.layers.contains(where: { $0.id == self.terrainEditing.sourceLayerID }) {
                    self.terrainEditing.sourceLayerID = palette.fallbackLayerID
                }
                self.terrainEditing.usesTextureVariation = palette.layers.allSatisfy { $0.variation.isEnabled }
            }
            if let first = manifest.meshPrototypes.first,
               !self.terrainEditing.hasPrototypeSelection || !manifest.meshPrototypes.contains(where: { $0.id == self.terrainEditing.sourcePrototypeID }) {
                self.terrainEditing.sourcePrototypeID = first.id
            }
        }
    }

    @concurrent
    private static func readTerrainPalette(at file: URL) async throws -> TerrainManifestAsset {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let limit = TerrainManifestAsset.maximumEncodedBytes ?? 4 * 1_024 * 1_024
        guard let data = try handle.read(upToCount: limit + 1), data.count <= limit else {
            throw EditorTerrainSourceAuthoring.Failure.manifestTooLarge
        }
        return try TerrainManifestAsset(data: data)
    }

    /// Capture the tool before asynchronous picking. Only the hit point is resolved later.
    func terrainCommandAtPointerDown() -> (Vector3) -> EditorTerrainStrokeCommand {
        func points(_ point: Vector3) -> [TerrainBrushPoint] {
            [.init(position: point, time: 0), .init(position: point, time: 1 / 60)]
        }
        switch terrainEditing.sourceTool {
        case .sculpt:
            let preset = EditorTerrainBrushPreset.all.first { $0.name == terrainEditing.sourcePresetName }
            let operation: TerrainHeightBrushOperation
            switch terrainEditing.mode {
            case .raise: operation = .raise
            case .lower: operation = .lower
            case .smooth: operation = .smooth
            case .flatten: operation = .flatten
            }
            var settings = TerrainHeightBrushSettings(operation: preset?.operation ?? operation, radius: terrainEditing.radius, strength: terrainEditing.strength)
            settings.shape = preset?.shape ?? .softRound
            settings.terraceStep = preset?.step ?? 1
            settings.seed = terrainEditing.noise.seed
            settings.noiseAmplitude = terrainEditing.strength
            return { [settings] point in
                var brush = settings
                brush.targetHeight = point.y
                return .height(.init(settings: brush, points: points(point)))
            }
        case .paint, .erasePaint:
            var settings = TerrainSurfaceBrushSettings(
                operation: terrainEditing.sourceTool == .paint ? .paintLayer : .eraseLayer,
                radius: terrainEditing.radius,
                strength: terrainEditing.strength
            )
            settings.layerID = terrainEditing.sourceLayerID
            return { [settings] in .surface(.init(settings: settings, points: points($0))) }
        case .scatter, .eraseMeshes:
            var settings = TerrainInstanceBrushSettings(
                prototypeID: terrainEditing.sourcePrototypeID,
                operation: terrainEditing.sourceTool == .scatter ? .paint : .erase,
                radius: terrainEditing.radius,
                density: Float(terrainEditing.meshDensity)
            )
            settings.seed = terrainEditing.noise.seed
            let start = Float(terrainEditing.fixedSpin) * .pi / 180
            settings.yawRange = start...(start + Float(terrainEditing.randomSpin) * .pi / 180)
            settings.heightOffset = Float(terrainEditing.heightOffset)
            settings.alignToNormal = terrainEditing.alignToNormal
            settings.minimumDistance = Float(terrainEditing.vegetationSpacing)
            settings.scaleRange = Float(terrainEditing.vegetationScaleMin)...Float(terrainEditing.vegetationScaleMax)
            if settings.operation == .paint { settings.slopeRange = 0...Float(terrainEditing.vegetationSlope) }
            return { [settings] in .instances(.init(settings: settings, points: points($0))) }
        case .add, .subtract:
            let operand: TerrainVolumeOperand
            switch terrainEditing.volumeOperand {
            case "Box": operand = .primitive(.box(halfExtents: .one))
            case "Capsule": operand = .primitive(.capsule(radius: 1, halfHeight: 2))
            case "Palette mesh": operand = terrainEditing.sourceManifest?.meshPrototypes.first(where: { $0.id == terrainEditing.sourcePrototypeID })
                .map { .mesh(assetPath: $0.assetPath, scene: $0.scene) } ?? .primitive(.sphere(radius: 1))
            default: operand = .primitive(.sphere(radius: 1))
            }
            let add = terrainEditing.sourceTool == .add
            let scale = Vector3(terrainEditing.radius)
            return { point in
                .volume(.init(
                    operation: add ? .union : .subtract,
                    operand: operand,
                    transform: .init(translation: point, rotation: .identity, scale: scale)
                ))
            }
        }
    }

    private func configureTerrainMaterials(addRules: Bool = true) {
        guard let manifest = terrainEditing.sourceManifest else { return }
        let variation = TerrainTextureVariation(isEnabled: terrainEditing.usesTextureVariation, seed: terrainEditing.noise.seed)
        guard let palette = EditorTerrainAutoPalette.make(
            existing: manifest.materials,
            variation: variation,
            addRules: addRules
        ) else {
            terrainEditing.sourceStatus = "Terrain material palette has no room for automatic layers or rules."
            return
        }
        performTerrainResourceCommand(.materials(palette))
    }

    /// Re-read the entity before importing. A scene edit can invalidate a displayed level.
    func addTerrainModel(_ choice: TerrainSceneModel, level: Int) -> Bool {
        guard terrainEditing.isEnabled, !terrainEditing.isSourceBusy, let context = terrainSourceContext,
            terrainEditing.lastTarget == selectedEditorID, hasTerrainSelection,
            let entity = sceneModel?.entities.first(where: { $0.id == choice.id }),
            let current = TerrainSceneModel(entity), let path = choice.levels[level], current.levels[level] == path,
            let file = try? EditorModelResource.resolve(path, sourceURL: sceneSourceURL, resourceRootURL: context.assetsRoot) else {
            terrainEditing.sourceFailure = "Check the selected model and its path in the scene."
            return false
        }
        performTerrainResourceCommand(.mesh(file))
        return true
    }

    private func registerTerrainMesh() {
        guard !terrainEditing.isSourceBusy else {
            return
        }
        if let file = terrainProjectFile(terrainEditing.meshReference) {
            performTerrainResourceCommand(.mesh(file))
            return
        }
        let selection = selectedEditorID, context = terrainSourceContext
        Task { @MainActor [weak self] in
            guard let file = await ProjectOpenPicker.pickAssetImportURLs()?.first, let self,
                self.selectedEditorID == selection, self.terrainSourceContext?.application === context?.application,
                self.terrainSourceContext?.assetsRoot == context?.assetsRoot else {
                return
            }
            self.performTerrainResourceCommand(.mesh(file))
        }
    }

    private func registerTerrainTexture() {
        guard !terrainEditing.isSourceBusy else {
            return
        }
        guard let manifest = terrainEditing.sourceManifest else { return }
        let used = Set(manifest.materials?.layers.map(\.id) ?? [])
        guard let id = (UInt16(0)...UInt16(31)).first(where: { !used.contains($0) }) else {
            return
        }
        let source = terrainEditing.sourceManifestURL
        if let file = terrainProjectFile(terrainEditing.textureReference) {
            performTerrainResourceCommand(.texture(file, layerID: id))
            return
        }
        let selection = selectedEditorID, context = terrainSourceContext
        Task { @MainActor [weak self] in
            guard let file = await ProjectOpenPicker.pickAssetImportURLs()?.first, let self,
                self.selectedEditorID == selection, self.terrainSourceContext?.application === context?.application,
                self.terrainSourceContext?.assetsRoot == context?.assetsRoot else {
                return
            }
            guard self.terrainEditing.sourceManifestURL == source,
                  let current = self.terrainEditing.sourceManifest,
                  current.materials?.layers.contains(where: { $0.id == id }) != true else { return }
            self.performTerrainResourceCommand(.texture(file, layerID: id))
        }
    }

    private func terrainProjectFile(_ reference: String) -> URL? {
        guard let context = terrainSourceContext, !reference.isEmpty else {
            return nil
        }
        let relative = reference.hasPrefix("@res://") ? String(reference.dropFirst(7)) : reference
        let root = context.assetsRoot.resolvingSymlinksInPath().standardizedFileURL
        let file = root.appendingPathComponent(relative).resolvingSymlinksInPath().standardizedFileURL
        guard file.path.hasPrefix(root.path + "/"), FileManager.default.fileExists(atPath: file.path) else {
            return nil
        }
        return file
    }

    private func rejectHeightfieldTool() -> Bool {
        guard isMeshTerrainSource(for: selectedEditorID) else {
            return false
        }
        terrainEditing.sourceFailure = nil
        terrainEditing.sourceStatus = "Choose a Heightfield for this tool."
        return true
    }

    func performTerrainResourceCommand(_ command: EditorTerrainStrokeCommand) {
        guard !terrainEditing.isSourceBusy, let context = terrainSourceContext else {
            return
        }
        if isMeshTerrainSource(for: selectedEditorID) {
            switch command {
            case .materials, .mesh, .texture: performMeshTerrainResources(command)
            default: _ = rejectHeightfieldTool()
            }
            return
        }
        let selection = selectedEditorID
        // Explicit commands (including the first model import) have no active brush gesture.
        terrainEditing.sourceReleaseRequested = true
        terrainEditing.sourceGeneration = UUID()
        let generation = terrainEditing.sourceGeneration
        terrainEditing.isSourceBusy = true
        terrainEditing.sourceFailure = nil
        terrainEditing.sourceTask = Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            defer { self.finishSourceTerrainTask(generation: generation) }
            do {
                guard let hit = try await context.application.withWorldAccess({ self.selectedTerrainSourceHit(for: selection) }) else {
                    throw EditorTerrainSourceAuthoring.Failure.unavailable
                }
                try await self.runTerrainSourceCommand(command, hit: hit, generation: generation)
            } catch {
                if self.terrainEditing.sourceGeneration == generation { self.terrainEditing.sourceStatus = "Terrain stroke could not be saved. Try again." }
            }
        }
    }

    func createTerrainSource(parentID: String? = nil, backend override: EditorTerrainCreationBackend? = nil,
                             noise: EditorTerrainNoise? = nil, selectCreated: Bool = true) {
        guard !terrainEditing.isSourceBusy, let context = terrainSourceContext, let baseline = sceneModel else {
            return
        }
        let settings = noise ?? terrainEditing.noise
        let backend = override ?? terrainEditing.creationBackend
        terrainEditing.sourceGeneration = UUID()
        let generation = terrainEditing.sourceGeneration
        terrainEditing.isSourceBusy = true
        terrainEditing.sourceTask = Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            defer { self.finishSourceTerrainTask(generation: generation) }
            var meshReceipt: EditorMeshTerrainCreation.Receipt?
            do {
                let file = context.assetsRoot.appendingPathComponent("terrain-\(UUID().uuidString.lowercased()).aterrain")
                if backend == .mesh {
                    meshReceipt = try await EditorMeshTerrainCreation.create(at: file, noise: settings)
                } else {
                    try await Self.writeNewTerrain(at: file, noise: settings)
                }
                guard !Task.isCancelled, self.terrainEditing.sourceGeneration == generation, self.sceneModel == baseline else {
                    if let meshReceipt { await EditorMeshTerrainCreation.discard(meshReceipt) }
                    return
                }
                var model = baseline
                let parent = parentID ?? model.entities.first(where: { $0.name == "Environment" })?.id ?? model.addEntity(name: "Environment", parentID: nil).id
                let id = model.addEntity(name: L10n.tr(backend == .mesh ? "Mesh Terrain" : "Terrain"), parentID: parent).id
                model.addComponent(typeName: EditorBuiltInComponentType.visibility, to: id)
                guard let index = model.entities.firstIndex(where: { $0.id == id }) else {
                    if let meshReceipt { await EditorMeshTerrainCreation.discard(meshReceipt) }
                    return
                }
                model.entities[index].components[EditorBuiltInComponentType.terrain3DSource] = EditorTerrainSourcePayload.encode(
                    Terrain3DSource(source: "@res://" + file.lastPathComponent, streamingRadius: nil, queries: .init())
                )
                if backend == .mesh {
                    let identity = MeshTerrain3DIdentity()
                    model.entities[index].components[String(reflecting: MeshTerrain3DIdentity.self)] = ["id": .string(identity.id.uuidString)]
                }
                model.editor?.selectedEntity = selectCreated ? id : baseline.editor?.selectedEntity
                self.sceneModel = model
                if selectCreated, self.terrainEditing.isEnabled, self.terrainEditing.lastTarget != nil {
                    self.terrainEditing.lastTarget = id
                    self.terrainEditing.sourceManifest = nil
                    self.terrainEditing.sourcePrototypeID = 0
                    self.terrainEditing.hasPrototypeSelection = false
                }
                if selectCreated { self.selectedEditorID = id }
                self.publishTerrainDocument()
                meshReceipt = nil
                _ = self.reloadSceneRuntimeIfReady()
                self.refreshTerrainSourceControls()
            } catch {
                if let meshReceipt { await EditorMeshTerrainCreation.discard(meshReceipt) }
                if !(error is CancellationError), self.terrainEditing.sourceGeneration == generation {
                    self.terrainEditing.sourceStatus = "Terrain stroke could not be saved. Try again."
                }
            }
        }
    }

    @concurrent
    private static func writeNewTerrain(at file: URL, noise: EditorTerrainNoise) async throws {
        var terrain = Terrain3D(resolution: 129, size: 128)
        for z in 0..<129 {
            try Task.checkCancellation()
            for x in 0..<129 { terrain.heights[z * 129 + x] = noise.height(x: Float(x) - 64, z: Float(z) - 64) }
        }
        let storage = try TerrainHeightStorage(importing: terrain)
        var regions: [TerrainRegionAsset] = []
        for coordinate in storage.resourceCoordinates {
            if let region = try storage.regionAsset(at: coordinate) { regions.append(region) }
        }
        let manifest = TerrainManifestAsset(spacing: 1, originX: -64, originZ: -64)
        _ = try await AssetsManager.saveTerrainRegions(regions, manifest: manifest, at: file.path)
    }
}

/// Preserve authored indices even when an intermediate file needs external resources.
struct TerrainSceneModel {
    let id: String
    let name: String
    let levels: [Int: String]

    init?(_ entity: EditorSceneEntity) {
        guard let payload = entity.components[EditorBuiltInComponentType.model3DSource],
            case let .string(base)? = payload["source"] else { return nil }
        var files = [0: base]
        if case let .object(lod)? = payload["lod"], case let .array(sources)? = lod["sources"] {
            for (index, value) in sources.enumerated() {
                if case let .string(path) = value { files[index + 1] = path }
            }
        }
        levels = files.filter { ["glb", "vox"].contains(URL(fileURLWithPath: $0.value).pathExtension.lowercased()) }
        guard !levels.isEmpty else { return nil }
        id = entity.id
        name = entity.name
    }
}
