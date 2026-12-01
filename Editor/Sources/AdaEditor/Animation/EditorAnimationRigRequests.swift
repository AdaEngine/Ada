import AdaEngine
import Foundation

extension EditorAnimationAuthoringService {
    func openRig(_ path: String) throws -> EditorAnimationRigDocument {
        let url = try resolve(path, extensions: ["rig3d"])
        if let cached = rigDocuments[url.path], !cached.isDiscarded {
            return cached
        }
        let bytes = try readRigBytes(path)
        let draft = try EditorAnimationRigDocument(
            url: url,
            relativePath: path,
            value: AnimationRigGraph.decode(bytes),
            savedBytes: bytes,
            resourceRoot: assetsURL
        )
        rigDocuments[url.path] = draft
        onRigDocumentOpened?(draft)
        return draft
    }

    func createRig(_ path: String, binding: AnimationRigBinding) throws -> EditorAnimationRigDocument {
        let url = try resolve(path, extensions: ["rig3d"])
        guard rigDocuments[url.path] == nil, !FileManager.default.fileExists(atPath: url.path),
            let root = binding.nodes.first(where: { $0.restTranslation != nil })
        else { throw rigFailure("Choose an editable source rig and an unused rig path.") }
        let graph = AnimationRigGraph(binding: binding, solver: .init(root: root.id))
        let draft = try EditorAnimationRigDocument(url: url, relativePath: path, value: graph, savedBytes: nil, resourceRoot: assetsURL)
        rigDocuments[url.path] = draft
        onRigDocumentOpened?(draft)
        return draft
    }

    func executeRig(_ request: AnimationAuthoringRequest, workbench: EditorWorkbenchViewModel) async throws -> [String: Any] {
        let generation = requestGeneration()
        if request.action == .rigCreate {
            guard let path = request.modelPath else { throw rigFailure("modelPath is required.") }
            let rig = try await rigForModel(path)
            try Task.checkCancellation()
            try checkGeneration(generation)
            return rigAcknowledgement(try createRig(request.path, binding: .init(rig: rig, sourceAsset: path)))
        }
        let document = try openRig(request.path)
        let revision = request.expectedRevision ?? (request.action.isReadOnly ? document.revision : "")
        try document.checkRevision(revision)
        if request.action == .rigSave || request.action == .rigBind {
            guard !workbench.animationWorkspaces.values.contains(where: { $0.rigDocument === document && $0.rigWireDraft != nil }) else {
                throw AnimationRigGraphError.invalidGraph
            }
        }
        switch request.action {
        case .rigApply:
            guard let edit = request.rigEdit else { throw rigFailure("rigEdit is required.") }
            try document.commit(edit.applying(to: document.value), expectedRevision: revision)
        case .rigSave: try document.save(expectedRevision: revision)
        case .rigUndo: try document.undo(expectedRevision: revision)
        case .rigRedo: try document.redo(expectedRevision: revision)
        case .rigReload: try document.reload(readRigBytes(request.path), expectedRevision: revision, discardChanges: request.discardChanges == true)
        case .rigDiscard:
            guard request.discardChanges == true else { throw rigFailure("Discard requires discardChanges: true.") }
            document.discard()
            rigDocuments[document.url.path] = nil
            onDocumentDiscarded?(document.relativePath)
            return ["path": document.relativePath, "discarded": true]
        case .rigSample: return try await sampleRig(document, request: request, generation: generation)
        case .rigPreview:
            guard (request.time ?? 0).isFinite, let workspace = workbench.animationWorkspaces.values.first(where: { $0.rigDocument === document }) else {
                throw rigFailure("Open the rig in an animation workspace and use a finite preview time.")
            }
            try workspace.requireNoUnkeyedPose()
            workspace.preview.playsAnimation = false
            workspace.preview.seekGraph(to: request.time ?? 0)
            workspace.mode = .rig
            workbench.selectDocument(id: workspace.document.id)
        case .rigBind: try await bindRig(document, request: request, workbench: workbench)
        case .rigInspect:
            var result = rigAcknowledgement(document)
            let graph = document.value
            result["rigID"] = graph.id
            result["modelPath"] = graph.binding.sourceAsset
            result["boneCount"] = graph.binding.nodes.count
            result["bones"] = try json(Array(graph.binding.nodes.dropFirst(request.offset ?? 0).prefix(request.limit ?? 128)))
            result["rigEdit"] = try json(
                AnimationRigGraph.Edit(controls: graph.controls, solver: graph.solver, wires: graph.wires, nodePositions: graph.nodePositions)
            )
            return result
        default: throw rigFailure("Expected a rig action.")
        }
        return rigAcknowledgement(document)
    }

    private func sampleRig(_ document: EditorAnimationRigDocument, request: AnimationAuthoringRequest, generation: UUID) async throws -> [String: Any] {
        let time = request.time ?? 0
        guard time.isFinite else { throw rigFailure("Rig sample time must be finite.") }
        let revision = document.revision
        var player: SkeletalAnimationPlayer
        if let path = request.rigLibraryPath, let clip = request.clipID {
            let library = try open(path)
            if let expected = request.rigLibraryRevision { try library.checkRevision(expected) }
            player = try library.library.sample(clipID: clip, at: time)
        } else if let clip = request.sourceClip {
            let model = try await animationsForModel(document.value.binding.sourceAsset)
            try Task.checkCancellation()
            try checkGeneration(generation)
            try document.checkRevision(revision)
            player = try SkeletalAnimationPlayer(rig: model.rig, clips: model.clips)
            try player.play(clip, transitionDuration: 0)
            player.seek(to: time)
        } else {
            player = try SkeletalAnimationPlayer(rig: document.value.binding.makeRig(), clips: [])
        }
        if let clip = player.clipIndex, time == player.clips[clip].duration {
            player.repeats = false
            player.seek(to: time)
        }
        try player.setRigGraph(document.value)
        var result = rigAcknowledgement(document)
        result["diagnostics"] = player.rigDiagnostics.map { goal -> [String: Any] in
            var value: [String: Any] = ["id": goal.id, "status": goal.status.rawValue]
            if let error = goal.positionError, error.isFinite { value["positionError"] = error }
            if let error = goal.rotationError, error.isFinite { value["rotationError"] = error }
            if let detail = goal.detail { value["detail"] = detail }
            return value
        }
        result["total"] = player.globalTransforms.count
        result["poses"] = player.globalTransforms.enumerated().dropFirst(request.offset ?? 0).prefix(request.limit ?? 128).map { index, matrix in
            ["bone": document.value.binding.nodes[index].id, "matrix": (0..<4).flatMap { column in (0..<4).map { matrix[column, $0] } }] as [String: Any]
        }
        result["rendered"] = false
        return result
    }

    private func bindRig(_ document: EditorAnimationRigDocument, request: AnimationAuthoringRequest, workbench: EditorWorkbenchViewModel) async throws {
        let generation = requestGeneration()
        let revision = document.revision
        try document.requireSavedSnapshot()
        guard let scenePath = request.scenePath, let owner = request.entityID,
            let scene = workbench.openDocuments.compactMap({ value -> EditorSceneDocument? in
                if case .scene(let scene) = value, scene.relativePath == scenePath {
                    return scene
                }
                return nil
            }).first, !scene.isReadOnly, EditorAgentSceneToolService.revision(for: scene.content) == request.sceneRevision,
            let payload = scene.sceneModel?.entities.first(where: { $0.id == owner })?.components[EditorBuiltInComponentType.model3DSource],
            var source = try EditorComponentRegistry.decode(typeName: EditorBuiltInComponentType.model3DSource, payload: payload) as? Model3DSource
        else { throw rigFailure("Choose an editable scene model with a current scene revision.") }
        let sceneURL = scene.absolutePath.map { URL(fileURLWithPath: $0) }
        let modelURL = try EditorModelResource.resolve(source.source, sourceURL: sceneURL, resourceRootURL: assetsURL)
        let model = try await animationsForModel(String(modelURL.path.dropFirst(projectURL.path.count + 1)))
        source.rigGraph = "@res://" + String(document.url.path.dropFirst(assetsURL.path.count + 1))
        source.rigBindings = request.rigBindings ?? source.rigBindings
        try source.validateRigGraph(document.value, rig: model.rig)
        try await validateRigMarkers(source.rigBindings, owner: owner, scene: scene, sceneURL: sceneURL)
        try Task.checkCancellation()
        try checkGeneration(generation)
        try document.checkRevision(revision)
        try document.requireSavedSnapshot()
        guard let current = workbench.sceneDocument(id: scene.id), !current.isReadOnly,
            EditorAgentSceneToolService.revision(for: current.content) == request.sceneRevision
        else { throw rigFailure("Scene changed while binding the rig.") }
        var candidate = payload
        candidate["rigGraph"] = .string(source.rigGraph ?? "")
        candidate["rigBindings"] = try JSONDecoder().decode(EditorSceneValue.self, from: JSONEncoder().encode(source.rigBindings))
        if let path = request.rigLibraryPath {
            let library = try open(path)
            try library.checkRevision(request.rigLibraryRevision ?? "")
            try library.requireSavedSnapshot()
            let reference = "@res://" + String(library.url.path.dropFirst(assetsURL.path.count + 1))
            if !source.animationLibraries.contains(reference) { source.animationLibraries.append(reference) }
            candidate["animationLibraries"] = try JSONDecoder().decode(EditorSceneValue.self, from: JSONEncoder().encode(source.animationLibraries))
            if let clip = request.clipID {
                let name = library.library.runtimeName(for: clip)
                guard library.library.clips.contains(where: { $0.id == clip }) else { throw rigFailure("The selected clip does not exist in the saved library.") }
                source.animation = name
                candidate["animation"] = .string(name)
            }
        }
        let libraries = try savedDocuments(references: source.animationLibraries, sceneURL: sceneURL).map(\.library)
        let clips = try source.resolvedAnimationClips(importedClips: model.clips, rig: model.rig, libraries: libraries)
        var player = try SkeletalAnimationPlayer(rig: model.rig, clips: clips)
        try player.setRigGraph(document.value)
        workbench.updateSceneModelDocument(id: current.id, status: L10n.tr("Full Body IK")) { model in
            if let index = model.entities.firstIndex(where: { $0.id == owner }) {
                model.entities[index].components[EditorBuiltInComponentType.model3DSource] = candidate
            }
        }
    }

    private func validateRigMarkers(_ bindings: [String: AnimationRigSceneBinding], owner: String, scene: EditorSceneDocument, sceneURL: URL?) async throws {
        guard !bindings.isEmpty else {
            return
        }
        let entities = Dictionary(uniqueKeysWithValues: (scene.sceneModel?.entities ?? []).map { ($0.id, $0) })
        var skeletal: [URL: Bool] = [:]
        for binding in bindings.values {
            guard let ancestry = Self.rigMarkerAncestry(binding.entity, owner: owner, entities: entities) else {
                throw rigFailure("Choose an external scene marker for \(binding.entity).")
            }
            for entity in ancestry {
                guard let payload = entity.components[EditorBuiltInComponentType.model3DSource],
                      let reference = payload["source"]?.stringValue, !reference.isEmpty else { continue }
                let url = try EditorModelResource.resolve(reference, sourceURL: sceneURL, resourceRootURL: assetsURL)
                guard ["glb", "gltf"].contains(url.pathExtension.lowercased()) else { continue }
                if skeletal[url] == nil {
                    skeletal[url] = try await animationsForModel(String(url.path.dropFirst(projectURL.path.count + 1))).isSkeletal
                }
                guard skeletal[url] == false else { throw rigFailure("Choose a marker outside the animated model hierarchy: \(binding.entity).") }
            }
        }
    }

    static func rigMarkerAncestry(_ marker: String, owner: String, entities: [String: EditorSceneEntity]) -> [EditorSceneEntity]? {
        var ancestry: [EditorSceneEntity] = []
        var visited: Set<String> = []
        var next: String? = marker
        while let id = next {
            guard id != owner, visited.insert(id).inserted, let entity = entities[id] else {
                return nil
            }
            ancestry.append(entity)
            next = entity.parent
        }
        return ancestry
    }

    private func readRigBytes(_ path: String) throws -> Data {
        let url = try resolve(path, extensions: ["rig3d"])
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: AnimationRigGraph.maximumEncodedBytes + 1) ?? Data()
        guard data.count <= AnimationRigGraph.maximumEncodedBytes else { throw AnimationRigGraphError.limitExceeded }
        return data
    }

    private func json<T: Encodable>(_ value: T) throws -> Any { try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) }

    private func rigAcknowledgement(_ document: EditorAnimationRigDocument) -> [String: Any] {
        [
            "path": document.relativePath, "revision": document.revision, "dirty": document.isDirty, "canUndo": document.canUndo,
            "canRedo": document.canRedo,
        ]
    }

    private func rigFailure(_ message: String) -> AnimationAuthoringError { .init(.conflict, itemID: "rig", message: message) }
}
