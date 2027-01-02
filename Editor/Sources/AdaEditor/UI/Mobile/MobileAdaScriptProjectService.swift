#if os(iOS) || os(Android)
import AdaEngine
import Foundation
import SloppyRuntime

@MainActor
enum MobileAdaScriptProjectService {
    static func projectURL(for id: UUID) throws -> URL {
        try projectsDirectory().appendingPathComponent(id.uuidString, isDirectory: true)
    }

    static func loadProjects() -> [MobileEditorProject] {
        (try? MobileEditorProjectStore(directory: projectsDirectory()).load()) ?? []
    }

    static func saveProjects(_ projects: [MobileEditorProject]) throws {
        try MobileEditorProjectStore(directory: projectsDirectory()).save(projects)
    }

    static func renameProject(id: UUID, to title: String) throws -> [MobileEditorProject] {
        try MobileEditorProjectStore(directory: projectsDirectory()).rename(id: id, to: title)
    }

    static func deleteProject(id: UUID) throws -> [MobileEditorProject] {
        try MobileEditorProjectStore(directory: projectsDirectory()).delete(id: id)
    }

    /// Only creation (including simulator fixture creation) may seed project files.
    static func prepare(_ project: MobileEditorProject) throws -> URL {
        let directory = try projectURL(for: project.id)
        guard !FileManager.default.fileExists(atPath: directory.path) else {
            return directory
        }
        let sourceDirectory = directory.appendingPathComponent("Sources", isDirectory: true)
        let sceneDirectory = directory.appendingPathComponent("Assets/Scenes", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sceneDirectory, withIntermediateDirectories: true)

        let metadataURL = ProjectSystem.metadataURL(forProjectAt: directory)
        if !FileManager.default.fileExists(atPath: metadataURL.path) {
            var metadata = ProjectSystem.defaultProject(projectName: project.title, buildSystem: .adaScript)
            metadata.project.id = project.id.uuidString
            #if os(Android)
            metadata.run.destination = .android
            #else
            metadata.run.destination = .iPadOS
            #endif
            metadata.runtime.moduleName = "MobileGame_\(project.id.uuidString.replacingOccurrences(of: "-", with: ""))"
            metadata.runtime.entry = .init(scene: SceneDocumentFormat.defaultScenePath)
            try ProjectSystem.saveProject(metadata, at: directory)
        }

        let sceneURL = directory.appendingPathComponent(SceneDocumentFormat.defaultScenePath)
        if !FileManager.default.fileExists(atPath: sceneURL.path) {
            try SceneDocumentFormat.defaultSceneYAML(projectName: project.title)
                .write(to: sceneURL, atomically: true, encoding: .utf8)
        }
        let sourceURL = sourceDirectory.appendingPathComponent("Game.ada")
        if !FileManager.default.fileExists(atPath: sourceURL.path) {
            try "// Add AdaScript systems for this game.\n"
                .write(to: sourceURL, atomically: true, encoding: .utf8)
        }
        return directory
    }

    static func build(at directory: URL) async throws -> EditorAdaScriptProjectBuildArtifact {
        let artifact = try await EditorMobileAgentToolService(projectURL: directory).buildForPlay()
        #if os(Android)
        // Play can start from chat before a scene canvas has mounted. Join the
        // same preparation inside the cancellable build, before creating a world.
        try Task.checkCancellation()
        await AndroidStudioScenePreparation.pending(for: artifact)?.value
        try Task.checkCancellation()
        #endif
        return artifact
    }

    static func buildForAgent(using service: EditorMobileAgentToolService) async -> SloppyBuildResult {
        guard !Task.isCancelled else {
            return SloppyBuildResult(ok: false, summary: "Agent stopped.")
        }
        let result = await service.buildForAgent()
        return SloppyBuildResult(ok: result.ok, summary: result.payload)
    }

    private static func projectsDirectory() throws -> URL {
        #if os(Android)
        let documents = AndroidResourceBundle.filesDirectory
        #else
        let documents = try FileManager.default.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        #endif
        let directory = documents.appendingPathComponent("Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
#endif
