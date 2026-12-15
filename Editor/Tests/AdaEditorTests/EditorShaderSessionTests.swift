@testable import AdaEditor
import Foundation
import Testing

#if os(macOS) || os(Windows) || os(Linux)
@MainActor
@Suite struct EditorShaderSessionTests {
    @Test func formatsAndTargets() {
        #expect(EditorSourceLanguage.detect(fileName: "fox.gdshader") == .glsl)
        #expect(EditorSourceLanguage.detect(fileName: "mono.wesl") == .wgsl)
        #expect(!EditorShaderSession.accepts("raw.wgsl"))
        for file in ["fox.gdshader", "mono.wesl"] {
            for camera in [false, true] {
                let source = EditorShaderSession.template(file: file, camera: camera)
                #expect(EditorShaderSession.isCamera(source, file: file) == camera)
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_CANVAS_BAKER"] != nil))
    func templatesAndLivePreview() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = EditorShaderSession()
        for file in ["ice.wesl", "fire.gdshader"] {
            for camera in [false, true] {
                session.newCamera = camera
                session.newName = camera ? "camera" : "sprite"
                session.newLanguage = file.hasSuffix(".wesl") ? "WESL" : "Godot"
                session.create(in: root)
                #expect(session.camera == camera)
                session.save()
                #expect(session.publishing)
                session.close()
                await session.waitForCompilation()
                #expect(session.document == nil)
                try #require(!session.failed, Comment(rawValue: session.status))
                session.close()
            }
        }
        let source = root.appendingPathComponent("sprite.wesl")
        #expect(FileManager.default.fileExists(atPath: source.appendingPathExtension("canvasmaterial").path))
        let reference = "@res://sprite.wesl.canvasmaterial"
        let original = try String(contentsOf: source, encoding: .utf8)
        let committed = try EditorShaderPreview.read(reference, root: root, preview: false)
        session.open(source, root: root)
        session.edit("incomplete")
        session.edit(original.replacingOccurrences(of: "0.65", with: "0.25"))
        await session.waitForCompilation()
        try #require(!session.failed, Comment(rawValue: session.status))
        func currentPreview() throws -> Data {
            try EditorShaderPreview.$active.withValue(session.preview) {
                try EditorShaderPreview.read(reference, root: root, preview: true)
            }
        }
        let preview = try currentPreview()
        #expect(try EditorShaderPreview.read(reference, root: root, preview: true) == committed)
        #expect(preview != committed)
        #expect(try EditorShaderPreview.read(reference, root: root, preview: false) == committed)
        session.setLive(false)
        session.edit("invalid")
        session.compile()
        await session.waitForCompilation()
        #expect(session.failed)
        #expect(try currentPreview() == preview)
        session.discard()
        #expect(try currentPreview() == committed)
        #expect(try String(contentsOf: source, encoding: .utf8) == original)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_CANVAS_BAKER"] != nil))
    func resetRequiresTheReviewedSceneAndSavesItsChanges() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("effect.wesl")
        let artifact = source.appendingPathExtension("canvasmaterial")
        let original = EditorShaderSession.template(file: source.lastPathComponent, camera: false)
        try Data(original.utf8).write(to: source)
        let first = try await EditorShaderImporter.compile(source: source, root: root, text: original, camera: false)
        try EditorShaderImporter.publish(data: first, source: source, root: root, camera: false)
        let file = root.appendingPathComponent("Main.ascn")
        let content = """
        {"format":"ada.scene","schemaVersion":1,"engineVersion":"1.0.0","scene":{"id":"1","name":"Main"},
        "entities":[{"id":"2","name":"Hero","enabled":true,"components":{
        "AdaSprite.Sprite":{"shader":{"path":"@res://effect.wesl.canvasmaterial","values":{"amount":{"kind":"float","value":[0.5]}}}}
        }}]}
        """
        try Data(content.utf8).write(to: file)
        let scene = EditorSceneDocument(
            id: "scene:Main",
            title: "Main",
            relativePath: "Main.ascn",
            absolutePath: file.path,
            content: content,
            lastSavedContent: content,
            sceneModel: try EditorSceneModel.decode(from: content),
            isDirty: false,
            loadSummary: EditorSceneFileLoader.summary(from: content)
        )
        for closes in [true, false] {
            let bench = EditorWorkbenchViewModel(openDocuments: [.scene(scene)], activeDocumentID: scene.id)
            let editor = EditorViewModel(workbench: bench)
            let session = editor.shaderSession
            session.open(source, root: root)
            session.edit("fn sprite(uv: vec2f, tint: vec4f) -> vec4f { return sample_sprite(uv) * tint; }")
            session.save()
            await session.waitForCompilation()
            try #require(session.invalidFields == ["amount"], Comment(rawValue: session.status))
            if closes { bench.closeDocument(id: scene.id) }
            session.confirmReset()
            await session.waitForCompilation()
            #expect(session.failed == closes, Comment(rawValue: session.status))
            #expect((try Data(contentsOf: artifact) == first) == closes)
            #expect(try String(contentsOf: file, encoding: .utf8).contains("amount") == closes)
        }
    }

    @Test func multiSceneResetRollsBackOnConflictOrPublishFailure() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let updates = try ["First", "Second"].map { name in
            let path = root.appendingPathComponent(name)
            let data = Data("before".utf8)
            try data.write(to: path)
            let scene = EditorSceneDocument(
                id: name,
                title: name,
                relativePath: name,
                absolutePath: path.path,
                content: "after",
                isDirty: false,
                loadSummary: EditorSceneLoadSummary(entityCount: 0, warnings: [])
            )
            return EditorShaderSceneChange(file: path, original: data, updated: scene)
        }
        #expect(throws: EditorShaderImporter.Failure.stale) {
            try EditorShaderSceneChange.commit(updates) { throw EditorShaderImporter.Failure.stale }
        }
        for item in updates {
            #expect(try Data(contentsOf: item.file) == item.original)
        }
        let external = Data("external".utf8)
        try external.write(to: updates[1].file)
        #expect(throws: (any Error).self) {
            try EditorShaderSceneChange.commit(updates) { Issue.record("Conflict must stop publication") }
        }
        #expect(try Data(contentsOf: updates[0].file) == updates[0].original)
        #expect(try Data(contentsOf: updates[1].file) == external)
    }

    @Test func unsavedConflictAndDiscard() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("test.wesl")
        try Data("original".utf8).write(to: source)
        let session = EditorShaderSession()
        session.live = false
        session.open(source, root: root)
        session.edit("draft")
        #expect(session.dirty)
        #expect(try String(contentsOf: source, encoding: .utf8) == "original")
        try Data("external".utf8).write(to: source)
        session.save()
        #expect(session.dirty)
        #expect(try String(contentsOf: source, encoding: .utf8) == "external")
        session.close()
        #expect(session.needsDecision)
        session.discard()
        #expect(session.document == nil)
    }
}
#endif
