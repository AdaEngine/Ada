@testable import AdaEditor
@_spi(AdaEngine) import AdaEngine
import AdaSpine
import Foundation
import Testing

@MainActor
@Suite("Mobile Studio scene validation", .serialized)
struct MobileEditorSceneValidationTests {
    @Test("Built-in components retain the qualified names used by saved projects")
    func storedComponentNames() throws {
        EditorComponentRegistry.registerBuiltIns()
        #expect(EditorBuiltInComponentType.spineSource == String(reflecting: SpineSource.self))
        #expect(EditorBuiltInComponentType.transform == String(reflecting: Transform.self))
        #expect(EditorBuiltInComponentType.camera == String(reflecting: Camera.self))
        #expect(EditorBuiltInComponentType.model3DSource == String(reflecting: Model3DSource.self))
        let component = try EditorComponentRegistry.decode(typeName: String(reflecting: NoFrustumCulling.self), payload: [:])
        #expect(component is NoFrustumCulling)
    }

    @Test("The mobile build check loads a real scene and rejects unknown components")
    func rejectsUnknownComponentAndAcceptsRepair() throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let sceneURL = root.appendingPathComponent(SceneDocumentFormat.defaultScenePath)
        var model = try EditorSceneModel.decode(from: String(contentsOf: sceneURL, encoding: .utf8))
        let entity = model.addEntity(name: "Player")
        let index = try #require(model.entities.firstIndex { $0.id == entity.id })
        model.entities[index].components["Game.MissingMovement"] = [:]
        try model.encodedYAML().write(to: sceneURL, atomically: true, encoding: .utf8)

        let project = try ProjectSystem.loadProject(at: root)
        // Compilation and YAML parsing alone used to report success for this project.
        let broken = try EditorAdaScriptProjectBuilder().prepare(project: project, at: root)
        do {
            try MobileEditorSceneValidation.validate(broken, at: root)
            Issue.record("The mobile check accepted an unknown component")
        } catch let error as EditorAdaScriptProjectBuildError {
            guard case let .startupSceneInvalid(path, message) = error else { throw error }
            #expect(path == SceneDocumentFormat.defaultScenePath)
            #expect(message.contains("Unknown component: Game.MissingMovement"))
        }

        model.entities[index].components.removeValue(forKey: "Game.MissingMovement")
        try model.encodedYAML().write(to: sceneURL, atomically: true, encoding: .utf8)
        let repaired = try EditorAdaScriptProjectBuilder().prepare(project: project, at: root)
        try MobileEditorSceneValidation.validate(repaired, at: root)
    }

    @Test("The mobile build check follows nested scene references")
    func rejectsUnknownComponentInNestedScene() throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let sceneURL = root.appendingPathComponent(SceneDocumentFormat.defaultScenePath)
        var model = try EditorSceneModel.decode(from: String(contentsOf: sceneURL, encoding: .utf8))
        let entity = model.addEntity(name: "Nested")
        let index = try #require(model.entities.firstIndex { $0.id == entity.id })
        model.entities[index].components[EditorBuiltInComponentType.sceneInstance] = ["scene": .string("@res://Scenes/Enemy.ascn")]
        try model.encodedYAML().write(to: sceneURL, atomically: true, encoding: .utf8)
        let nestedURL = root.appendingPathComponent("Assets/Scenes/Enemy.ascn")
        var nested = try EditorSceneModel.decode(from: String(contentsOf: sceneURL, encoding: .utf8))
        nested.entities[index].components = ["Game.MissingEnemy": [:]]
        try nested.encodedYAML().write(to: nestedURL, atomically: true, encoding: .utf8)

        let project = try ProjectSystem.loadProject(at: root)
        let artifact = try EditorAdaScriptProjectBuilder().prepare(project: project, at: root)
        do {
            try MobileEditorSceneValidation.validate(artifact, at: root)
            Issue.record("The mobile check accepted an invalid nested scene")
        } catch let error as EditorAdaScriptProjectBuildError {
            #expect(error.localizedDescription.contains("@res://Scenes/Enemy.ascn"))
            #expect(error.localizedDescription.contains("Unknown component: Game.MissingEnemy"))
        }
    }

    @Test("Play checks other project scenes and can retry after a repair")
    func playValidatesAllScenes() async throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let initialScene = root.appendingPathComponent(SceneDocumentFormat.defaultScenePath)
        let otherScene = root.appendingPathComponent("Assets/Scenes/Other.ascn")
        let valid = try String(contentsOf: initialScene, encoding: .utf8)
        var model = try EditorSceneModel.decode(from: valid)
        let entity = model.addEntity(name: "Enemy")
        let index = try #require(model.entities.firstIndex { $0.id == entity.id })
        model.entities[index].components["Game.MissingEnemy"] = [:]
        try model.encodedYAML().write(to: otherScene, atomically: true, encoding: .utf8)

        let builds = MobileEditorPlayPreparation()
        let service = EditorMobileAgentToolService(projectURL: root)
        let invalid = await service.buildForAgent()
        #expect(!invalid.ok)
        #expect(invalid.payload.contains("Game.MissingEnemy"))
        do {
            _ = try await builds.run { try await service.buildForPlay() }
            Issue.record("Play accepted an invalid non-startup scene")
        } catch let error as EditorAdaScriptProjectBuildError {
            guard case let .startupSceneInvalid(path, message) = error else { throw error }
            #expect(path == "Assets/Scenes/Other.ascn")
            #expect(message.contains("Game.MissingEnemy"))
        }

        try valid.write(to: otherScene, atomically: true, encoding: .utf8)
        let repaired = await service.buildForAgent()
        #expect(repaired.ok)
        #expect(repaired.payload == service.build().payload)
        let artifact = try await builds.run { try await service.buildForPlay() }
        #expect(artifact.report == (try service.buildArtifact()).report)
        #expect(artifact.entry.scene == SceneDocumentFormat.defaultScenePath)
    }

    @Test("Only the newest Play request can return a prepared runtime")
    func supersededPlayIsDiscarded() async throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let service = EditorMobileAgentToolService(projectURL: root)
        let builds = MobileEditorPlayPreparation()
        let compiled = try await service.buildForPlay()
        var completedReplacement = false
        do {
            _ = try await builds.run {
                // Finish a second request before the first one returns. Simulate a
                // compiler that cannot be interrupted in the middle of a pass.
                let replacement = Task { @MainActor in
                    try await builds.run { try await service.buildForPlay() }
                }
                let latest = try await replacement.value
                completedReplacement = latest.report == compiled.report
                return compiled
            }
            Issue.record("A superseded artifact escaped to the presenter")
        } catch is CancellationError {
            #expect(completedReplacement)
        }
        do {
            _ = try await builds.run {
                builds.cancel()
                return compiled
            }
            Issue.record("A cancelled artifact escaped to the presenter")
        } catch is CancellationError {
            let retry = try await builds.run { try await service.buildForPlay() }
            #expect(retry.report == compiled.report)
        }
    }

    private func makeProject() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("MobileSceneValidation-\(UUID())")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Assets/Scenes"), withIntermediateDirectories: true)
        var project = ProjectSystem.defaultProject(projectName: "Mobile Game", buildSystem: .adaScript)
        project.runtime.entry = .init(scene: SceneDocumentFormat.defaultScenePath)
        try ProjectSystem.saveProject(project, at: root)
        try "// Scene validation fixture\n".write(to: root.appendingPathComponent("Sources/Game.ada"), atomically: true, encoding: .utf8)
        // An empty scene avoids renderer setup while still using the production YAML and loader paths.
        var model = try EditorSceneModel.decode(from: SceneDocumentFormat.defaultSceneYAML(projectName: "Mobile Game"))
        model.entities = []
        try model.encodedYAML().write(to: root.appendingPathComponent(SceneDocumentFormat.defaultScenePath), atomically: true, encoding: .utf8)
        return root
    }
}
