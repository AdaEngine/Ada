import AdaEngine
import Crypto
import Foundation
import Testing

@testable import AdaEditor

@Suite
struct EditorStudioExtensionStoreTests {
    @Test
    func rejectedUpdatePreservesInstalledWorkerAndUninstallRemovesIt() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EditorStudioExtensionStore(root: directory.appendingPathComponent("extensions", isDirectory: true), studioVersion: "1.2.0")
        let first = try archive(in: directory, version: "1.0.0", key: .init())
        let candidate = try await store.inspect(first)
        let item = try await store.install(candidate)

        let differentPublisher = try archive(in: directory, version: "1.1.0", key: .init())
        let update = try await store.inspect(differentPublisher)
        await #expect(throws: EditorStudioExtensionError.publisherChanged) { try await store.install(update) }
        #expect(await store.inventory() == [item])

        let worker = try await store.withWorker(for: item) { url in
            #expect(FileManager.default.fileExists(atPath: url.path))
            try await store.uninstall(item)
            #expect(try await store.isActive(item) == false)
            #expect(FileManager.default.fileExists(atPath: url.path))
            return url
        }
        #expect(await store.inventory().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: worker.path))
    }

    #if os(Windows)
    @Test @MainActor
    func draftSaveChecksTheUnopenedLibraryAndWritesOrdinaryTracks() throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let assets = project.appendingPathComponent("Assets", isDirectory: true)
        try FileManager.default.createDirectory(at: assets.appendingPathComponent("Animations"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: project) }
        let service = EditorAnimationAuthoringService(projectURL: project, assetsURL: assets)
        let rig = try SkeletalRig(nodes: [.init(parentIndex: nil, restPose: .init(), restMatrix: .identity, name: "Root")])
        let model = EditorAssetDocument(
            id: "asset:Motion.glb",
            title: "Motion.glb",
            relativePath: "Assets/Motion.glb",
            absolutePath: assets.appendingPathComponent("Motion.glb").path,
            assetReference: "@res://Motion.glb",
            kind: .model3D,
            fileExtension: "glb",
            byteCount: nil,
            modifiedAt: nil,
            errorMessage: nil
        )
        let workspace = EditorAnimationAssetWorkspace(document: model, service: service)
        workspace.preview.asset = ModelAsset3D(nodes: [], meshes: [], materials: [], scenes: [[]], defaultScene: 0, animationRig: rig)
        let binding = AnimationRigBinding(rig: rig, sourceAsset: model.relativePath)
        workspace.sourceLibrary = AnimationLibrary(binding: binding)
        let destination = try service.resolve(workspace.libraryPath, extensions: ["animlib"])
        let original = AnimationLibrary(id: "original", binding: binding)
        try original.encodedData().write(to: destination)
        let captured = try workspace.extensionTarget()
        #expect(service.documents.isEmpty)

        let edited = AnimationLibrary(id: "externally-edited", binding: binding)
        try edited.encodedData().write(to: destination)
        let track = AnimationLibraryTrack(nodeID: try #require(binding.nodes.first?.id), channel: .translation, keys: [
            .init(time: 0, value: [0, 0, 0]), .init(time: 1, value: [0, 0, 1]),
        ])
        let clip = AnimationLibraryClip(name: "Step", duration: 1, tracks: [track])
        #expect(throws: EditorStudioExtensionError.unavailable) { try workspace.saveExtensionClip(clip, target: captured) }
        #expect(service.documents.isEmpty)

        try workspace.saveExtensionClip(clip, target: workspace.extensionTarget())
        let saved = try AnimationLibrary.decode(Data(contentsOf: destination))
        #expect(saved.id == edited.id)
        #expect(saved.clips == [clip])
        #expect(try saved.compiledClips(for: rig).count == 1)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_EXTENSION_WSL_TEST"] == "1"))
    func signedWorkerProducesAnOrdinaryClipThroughWSL() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EditorStudioExtensionStore(root: directory.appendingPathComponent("extensions", isDirectory: true), studioVersion: "1.2.0")
        let candidate = try await store.inspect(archive(in: directory, version: "1.0.0", key: .init(), worker: Self.animationWorker))
        let item = try await store.install(candidate)
        let binding = AnimationRigBinding(sourceAsset: "Models/reference.glb", nodes: [
            .init(id: "root", name: "Root", restTranslation: .zero, restRotation: [0, 0, 0, 1], restScale: [1, 1, 1]),
        ])
        let worker = EditorStudioExtensionWorker(store: store)
        let clip = try await worker.generate(item: item, prompt: "Two steps", duration: 1, binding: binding) { _ in }
        #expect(clip.tracks.first?.nodeID == "root")
        #expect(clip.tracks.first?.keys.last?.value == [0, 0, 1])
        #expect(await store.inventory() == [item])
    }

    private static let animationWorker = """
    #!/bin/bash
    set -eu
    python3 -B - "$1" <<'PY'
    import json
    from pathlib import Path
    import sys
    path = Path(sys.argv[1])
    request = json.loads(path.read_text())
    assert request['binding']['sourceAsset'] == ''
    identity = {'protocolVersion': request['protocolVersion'], 'jobID': request['jobID']}
    track = {'id': 'root-motion', 'nodeID': request['binding']['nodes'][0]['id'], 'channel': 'translation',
             'interpolation': 'linear', 'keys': [{'id': 'first', 'time': 0, 'value': [0, 0, 0]},
                                                  {'id': 'last', 'time': 1, 'value': [0, 0, 1]}]}
    clip = {'id': 'generated-clip', 'name': 'Fixture motion', 'duration': 1, 'repeats': True, 'tracks': [track]}
    path.with_name('clip.json').write_text(json.dumps({**identity, 'clip': clip}))
    print(json.dumps({**identity, 'status': 'completed'}))
    PY
    """
    #endif

    private func archive(in directory: URL, version: String, key: Curve25519.Signing.PrivateKey, worker: String = "exit 0\n") throws -> URL {
        let body = Data(worker.utf8)
        let manifest = try JSONSerialization.data(withJSONObject: [
            "extensionID": "org.example.smoke-motion", "platform": "windows-x64", "version": version,
            "minimumStudioVersion": "1.2.0", "protocolVersion": 2, "worker": "worker.sh", "distribution": "Ubuntu",
            "publisherKey": key.publicKey.rawRepresentation.base64EncodedString(), "capability": "animation.generate",
            "panel": ["title": ["en": "Fixture", "ru": "Пример"], "clipName": ["en": "Motion", "ru": "Движение"]],
            "files": ["worker.sh": EditorStudioExtensionManifest.digest(body)],
        ])
        let archive = directory.appendingPathComponent(version + ".zip")
        try EditorPublicationZIP.encode([
            .init(path: "worker.sh", data: body), .init(path: "manifest.json", data: manifest),
            .init(path: "manifest.sig", data: try key.signature(for: manifest)),
        ]).write(to: archive)
        return archive
    }
}
