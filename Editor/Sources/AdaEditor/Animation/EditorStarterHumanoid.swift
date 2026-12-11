import AdaAnimation
import AdaAssets
import Foundation

struct EditorStarterHumanoid {
    let payload: EditorComponentPayload
    let modelPath: String
    let rigPath: String?

    static var bundledModel: URL? {
        Bundle.editor.url(forResource: "Mannequin", withExtension: "glb", subdirectory: "Assets/StarterHumanoid")
    }

    @concurrent
    static func load(_ resource: URL?) async throws -> (Data, SkeletalRig) {
        guard let resource else {
            throw AnimationRigGraphError.incompatibleRig
        }
        try Task.checkCancellation()
        let directory = resource.deletingLastPathComponent()
        let data = try Data(contentsOf: resource)
        let imported = try NativeGLTFLoader(resourceRoot: directory, maximumTotalBytes: EditorAnimationAuthoringService.maximumBytes)
            .load(data: data, baseURL: directory)
        guard imported.skins.count == 1, imported.skins[0].joints.count == 65,
              !imported.meshes.isEmpty, imported.animations.isEmpty else {
            throw AnimationRigGraphError.incompatibleRig
        }
        return (data, try GLTFAnimationAdapter.makeRig(nodes: imported.nodes, meshes: imported.meshes))
    }
}

extension EditorAnimationAuthoringService {
    func prepareStarterHumanoid(
        rigged: Bool,
        resource: URL? = EditorStarterHumanoid.bundledModel,
        validateDestination: () throws -> Void = {}
    ) async throws -> EditorStarterHumanoid {
        let generation = requestGeneration()
        let (data, skeleton) = try await EditorStarterHumanoid.load(resource)
        try Task.checkCancellation()
        try checkGeneration(generation)
        try validateDestination()

        let assetDirectory = String(assetsURL.path.dropFirst(projectURL.path.count + 1))
        let modelURL = try storeStarterAsset(data, folder: assetDirectory + "/Characters", name: "Mannequin", extension: "glb", reusesContent: true)
        let modelPath = starterProjectPath(modelURL)
        var payload = EditorComponentRegistry.defaultPayload(for: EditorBuiltInComponentType.model3DSource)
        payload["source"] = .string(starterReference(modelURL))

        guard rigged else {
            return .init(payload: payload, modelPath: modelPath, rigPath: nil)
        }
        let graph = try makeStarterRig(skeleton, modelPath: modelPath)
        let rigURL = try storeStarterAsset(
            graph.encodedData(),
            folder: assetDirectory + "/Animations",
            name: "Humanoid Rig",
            extension: "rig3d",
            reusesContent: false
        )
        payload["rigGraph"] = .string(starterReference(rigURL))
        return .init(payload: payload, modelPath: modelPath, rigPath: starterProjectPath(rigURL))
    }

    private func makeStarterRig(_ rig: SkeletalRig, modelPath: String) throws -> AnimationRigGraph {
        let binding = AnimationRigBinding(rig: rig, sourceAsset: modelPath)
        let player = try SkeletalAnimationPlayer(rig: rig, clips: [])
        guard let root = binding.nodes.first(where: { $0.name == "pelvis" }) else {
            throw AnimationRigGraphError.invalidBone("pelvis")
        }
        let goals: [(id: String, name: String, bone: String, pinned: Bool)] = [
            ("rightHand", "Right Hand", "hand_r", false),
            ("leftHand", "Left Hand", "hand_l", false),
            ("rightFoot", "Right Foot", "foot_r", true),
            ("leftFoot", "Left Foot", "foot_l", true),
        ]
        var controls: [AnimationRigGraph.Control] = []
        var effectors: [AnimationRigGraph.Effector] = []
        for goal in goals {
            guard let index = binding.nodes.firstIndex(where: { $0.name == goal.bone }),
                  let target = AnimationRigGraph.Target(matrix: player.globalTransforms[index]) else {
                throw AnimationRigGraphError.invalidBone(goal.bone)
            }
            controls.append(.init(id: goal.id, name: goal.name, shape: goal.pinned ? .box : .ring, target: target))
            effectors.append(.init(
                control: goal.id,
                bone: binding.nodes[index].id,
                rotationWeight: goal.pinned ? 1 : 0,
                pinned: goal.pinned
            ))
        }
        let graph = AnimationRigGraph(binding: binding, controls: controls, solver: .init(root: root.id, effectors: effectors))
        var verification = player
        try verification.setRigGraph(graph)
        return graph
    }

    private func storeStarterAsset(_ bytes: Data, folder: String, name: String, extension suffix: String, reusesContent: Bool) throws -> URL {
        let manager = FileManager.default
        let base = try starterDestination("\(folder)/\(name).\(suffix)", suffix: suffix)
        let parent = base.deletingLastPathComponent()
        if reusesContent, manager.fileExists(atPath: parent.path) {
            let candidates = try manager.contentsOfDirectory(at: parent, includingPropertiesForKeys: [.fileSizeKey, .isSymbolicLinkKey])
            for candidate in candidates.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where candidate.pathExtension == suffix {
                let stem = candidate.deletingPathExtension().lastPathComponent
                let prefix = name + " "
                let number = stem.hasPrefix(prefix) ? Int(stem.dropFirst(prefix.count)) : nil
                guard stem == name || number.map({ (2...10_000).contains($0) }) == true,
                      try candidate.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true
                else { continue }
                let resolved = try resolve("\(folder)/\(candidate.lastPathComponent)", extensions: [suffix])
                if resolved.path == candidate.standardizedFileURL.path, try starterContentsMatch(resolved, bytes: bytes) {
                    return resolved
                }
            }
        }
        for number in 1...10_000 {
            let basename = number == 1 ? name : "\(name) \(number)"
            let path = "\(folder)/\(basename).\(suffix)"
            let url = try starterDestination(path, suffix: suffix)
            if manager.fileExists(atPath: url.path) {
                continue
            }
            let parent = url.deletingLastPathComponent()
            try manager.createDirectory(at: parent, withIntermediateDirectories: true)
            guard try resolve(path, extensions: [suffix]) == url else {
                throw CocoaError(.fileWriteInvalidFileName)
            }
            let temporary = parent.appendingPathComponent(".starter-\(UUID().uuidString)")
            defer { try? manager.removeItem(at: temporary) }
            try bytes.write(to: temporary, options: .withoutOverwriting)
            do {
                #if os(Windows)
                try manager.moveItem(at: temporary, to: url)
                #else
                // A POSIX rename can replace a file published by another Studio process.
                try manager.linkItem(at: temporary, to: url)
                #endif
                return url
            } catch {
                guard manager.fileExists(atPath: url.path) else { throw error }
                if reusesContent, try resolve(path, extensions: [suffix]) == url, try starterContentsMatch(url, bytes: bytes) {
                    return url
                }
            }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    private func starterContentsMatch(_ url: URL, bytes: Data) throws -> Bool {
        let properties = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        return try properties.isRegularFile == true && properties.fileSize == bytes.count && Data(contentsOf: url) == bytes
    }

    private func starterDestination(_ path: String, suffix: String) throws -> URL {
        let url = try resolve(path, extensions: [suffix])
        guard url == projectURL.appendingPathComponent(path).standardizedFileURL else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        return url
    }

    private func starterProjectPath(_ url: URL) -> String {
        String(url.path.dropFirst(projectURL.path.count + 1))
    }

    private func starterReference(_ url: URL) -> String {
        "@res://" + String(url.path.dropFirst(assetsURL.path.count + 1))
    }
}
