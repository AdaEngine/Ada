import AdaEngine
import Crypto
import Foundation
import Testing

@testable import AdaEditor

@Suite
struct EditorStudioExtensionStoreTests {
    private static let platform = EditorStudioExtensionPlatform.current ?? .windowsX64
    @Test
    func rejectedUpdatePreservesInstalledWorkerAndUninstallRemovesIt() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EditorStudioExtensionStore(root: directory.appendingPathComponent("extensions", isDirectory: true), studioVersion: "1.2.0", hostPlatform: Self.platform)
        let signer = Curve25519.Signing.PrivateKey()
        let first = try archive(in: directory, version: "1.0.0", key: signer)
        let candidate = try await store.inspect(first)
        let item = try await store.install(candidate)

        let differentPublisher = try archive(in: directory, version: "1.1.0", key: .init())
        let update = try await store.inspect(differentPublisher)
        await #expect(throws: EditorStudioExtensionError.publisherChanged) { try await store.install(update) }
        let invalidWorker = try archive(in: directory, version: "1.2.0", key: signer, worker: Data("signed invalid worker".utf8))
        await #expect(throws: EditorStudioExtensionError.invalidPackage) { try await store.inspect(invalidWorker) }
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

    #if os(Windows) || os(Linux)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_SIGNED_PANEL_TEST_ZIP"] != nil)) @MainActor
    func packagedPanelParsesAndMounts() async throws {
        let archive = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ADAENGINE_SIGNED_PANEL_TEST_ZIP"]))
        let contents = try EditorStudioExtensionManifest.open(archive)
        for (name, data) in contents where name.hasSuffix(".ui") {
            _ = try UISceneDocument.decode(try #require(String(data: data, encoding: .utf8)))
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EditorStudioExtensionStore(root: root, studioVersion: "1.2.0", hostPlatform: Self.platform)
        let candidate = try await store.inspect(archive)
        let item = try await store.install(candidate)
        let package = try await store.toolPackage(for: item)
        let workbench = EditorWorkbenchViewModel()
        let panel = try EditorStudioExtensionSession.makePanel(package, catalog: workbench.uiCatalog, project: root)
        defer { panel.runtime.deactivate() }
        #expect(!panel.session.document.actions.isEmpty)
    }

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

    @Test @MainActor
    func verifiedPackageRunsAgainstTheInspectingStudioRelease() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let packageURL = try archive(in: directory, version: "1.0.0", key: .init(), extraMembers: """
            #if available(AdaStudio, 2.1, *)
            func identify(editor) {
                if #available(AdaStudio, 2.1, *) { message = "current"; }
                else { message = "wrongRuntime"; }
            }
            #else
            func identify(editor) { message = "fallback"; }
            #endif
            """)
        let bytes = try Data(contentsOf: packageURL)
        let workbench = EditorWorkbenchViewModel()
        let cases = [("1.2.0", "fallback"), ("2.1.0", "current"), ("editor-v2.10.0-20260101", "current")]
        for (index, (release, expected)) in cases.enumerated() {
            let store = EditorStudioExtensionStore(root: directory.appendingPathComponent(String(index)), studioVersion: release, hostPlatform: Self.platform)
            let candidate = try await store.inspect(packageURL)
            let item = try await store.install(candidate)
            let package = try await store.toolPackage(for: item)
            let panel = try EditorStudioExtensionSession.makePanel(package, catalog: workbench.uiCatalog, project: directory)
            defer { panel.runtime.deactivate() }
            _ = try panel.runtime.perform("identify", inputs: [:], scene: nil)
            #expect(panel.runtime.values["message"] == .string(expected))
        }
        #expect(try Data(contentsOf: packageURL) == bytes)
    }

    @Test @MainActor
    func installedPanelUsesVerifiedResourcesAndPackageScopedRequests() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EditorStudioExtensionStore(root: directory.appendingPathComponent("extensions", isDirectory: true), studioVersion: "1.2.0", hostPlatform: Self.platform)
        let candidate = try await store.inspect(archive(in: directory, version: "1.0.0", key: .init()))
        let item = try await store.install(candidate)
        let package = try await store.toolPackage(for: item)

        let ui = package.root.appendingPathComponent("Fixture.ui")
        try Data("tampered UI".utf8).write(to: ui)
        let workbench = EditorWorkbenchViewModel()
        let panel = try EditorStudioExtensionSession.makePanel(package, catalog: workbench.uiCatalog, project: directory)
        defer { panel.runtime.deactivate() }
        #expect(panel.session.document.root.id == "fixture-controls")
        let resources = try #require(panel.session.resources)
        let replacement = try UISceneDocument.decode("format: ada.ui\nschemaVersion: 1\nroot: {id: injected, type: VStack}\n")
        #expect(throws: UIDiagnostic.self) { try resources.publish(replacement, at: ui) }
        #expect(try resources.load(ui).root.id == "fixture-controls")
        try panel.runtime.deliverExtensionEvent(.object(["kind": .string("ready")]), inputs: [:])
        #expect(panel.runtime.values["message"] == .string("ready"))
        _ = try panel.runtime.perform("run", inputs: [:], scene: nil)
        #expect(panel.runtime.takeExtensionRequests() == [.object(["action": .string("run"), "parameters": .object(["custom": .string("Two steps")])])])
        await #expect(throws: EditorStudioExtensionError.invalidPackage) { try await store.toolPackage(for: item) }

        let local = try AdaScriptToolRuntime(sources: package.verified.sources, schema: item.schema, grantedPermissions: item.schema.permissions)
        try local.activate()
        defer { local.deactivate() }
        #expect(throws: (any Error).self) { try local.perform("run", inputs: [:], scene: nil) }
        #expect(local.takeExtensionRequests().isEmpty)
    }

    @Test @MainActor
    func preflightRejectsAnUnknownControlInAnInactiveBranch() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EditorStudioExtensionStore(root: directory.appendingPathComponent("extensions", isDirectory: true), studioVersion: "1.2.0", hostPlatform: Self.platform)
        let invalid = """
            format: ada.ui
            schemaVersion: 1
            root:
              id: branch
              type: If
              arguments: {condition: {value: false}}
              children:
                - {id: hidden, type: UnknownControl}
                - {id: visible, type: VStack}
            """
        let candidate = try await store.inspect(archive(in: directory, version: "1.0.0", key: .init(), panel: invalid))
        let package = EditorStudioExtensionStore.ToolPackage(root: directory, verified: candidate.verified, contents: candidate.contents)
        #expect(throws: UIDiagnostic.self) {
            try EditorStudioExtensionSession.makePanel(package, catalog: EditorWorkbenchViewModel().uiCatalog, project: directory)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_NATIVE_EXTENSION_WORKER"] != nil))
    func signedNativeWorkerProducesAnOrdinaryClipAndCancelsDescendants() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Motion Проверка " + UUID().uuidString, isDirectory: true)
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EditorStudioExtensionStore(root: directory.appendingPathComponent("extensions", isDirectory: true), studioVersion: "1.2.0", hostPlatform: Self.platform)
        let executable = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ADAENGINE_NATIVE_EXTENSION_WORKER"]))
        let payload = try Data(contentsOf: executable)
        let candidate = try await store.inspect(archive(in: directory, version: "1.0.0", key: .init(), worker: payload))
        let item = try await store.install(candidate)
        let binding = AnimationRigBinding(sourceAsset: "Models/reference.glb", nodes: [
            .init(id: "root", name: "Root", restTranslation: .zero, restRotation: [0, 0, 0, 1], restScale: [1, 1, 1]),
        ])
        let worker = EditorStudioExtensionWorker(store: store)
        let clip = try await worker.generate(item: item, parameters: .object(["custom": .string("Two steps")]), binding: binding) { _ in }
        #expect(clip.tracks.first?.nodeID == "root")
        #expect(clip.tracks.first?.keys.last?.value == [0, 0, 1])
        #expect(await store.inventory() == [item])

        let marker = directory.appendingPathComponent("child-marker")
        let events = AsyncStream<String>.makeStream()
        let job = Task {
            defer { events.continuation.finish() }
            return try await worker.generate(
                item: item,
                parameters: .object(["custom": .string("Two steps"), "marker": .string(marker.path)]),
                binding: binding
            ) { status in events.continuation.yield(status) }
        }
        var statuses = events.stream.makeAsyncIterator()
        #expect(await statuses.next() == "fixtureChildStarted")
        job.cancel()
        await #expect(throws: CancellationError.self) { try await job.value }
        try await Task.sleep(for: .seconds(2.2))
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }

    #endif

    private func archive(
        in directory: URL,
        version: String,
        key: Curve25519.Signing.PrivateKey,
        worker: Data? = nil,
        panel: String? = nil,
        extraMembers: String = ""
    ) throws -> URL {
        let workerName = Self.platform == .windowsX64 ? "worker.exe" : "worker"
        let payload = [
            workerName: worker ?? StudioExtensionTestExecutable.header(for: Self.platform),
            "Fixture.ada": Data("""
                @tool(id: "org.example.smoke-motion", name: "Motion Fixture", api: 2,
                platforms: ["windows", "linux"], permissions: ["editor.animations.read"])
                class MotionFixture {
                    @export var message = "";
                    \(extraMembers)
                    func activate(editor) { editor.addPanel(id: "main", title: "Motion Fixture", location: "right", ui: "Fixture.ui"); }
                    func onExtensionEvent(editor, notification) { message = notification["kind"]; }
                    func run(editor) { editor.requestExtension(["action": "run", "parameters": ["custom": "Two steps"]]); }
                }
                """.utf8),
            "Fixture.ui": Data((panel ?? """
                format: ada.ui
                schemaVersion: 1
                inputs:
                  - {name: message, type: string, defaultValue: ''}
                actions:
                  - {name: run}
                root:
                  id: fixture-controls
                  type: Button
                  arguments: {title: {binding: message}}
                  actions: {action: run}
                """).utf8),
        ]
        let manifest = try JSONSerialization.data(withJSONObject: [
            "extensionID": "org.example.smoke-motion", "platform": Self.platform.rawValue, "version": version,
            "minimumStudioVersion": "1.2.0", "protocolVersion": 4, "worker": workerName,
            "entryPoint": "Fixture.ada", "transport": "native",
            "publisherKey": key.publicKey.rawRepresentation.base64EncodedString(), "capability": "animation.generate",
            "files": payload.mapValues(EditorStudioExtensionManifest.digest),
        ])
        let archive = directory.appendingPathComponent(version + ".zip")
        let files = payload.merging([
            "manifest.json": manifest, "manifest.sig": try key.signature(for: manifest),
        ]) { first, _ in first }
        try EditorPublicationZIP.encode(files.map { .init(path: $0.key, data: $0.value) }).write(to: archive)
        return archive
    }
}
