#if os(Windows) || os(Linux)
import AdaEngine
import AdaScriptCompilerCore
#endif
import Foundation

enum EditorWindowsGameExportError: String, LocalizedError {
    case requiresAdaScript = "Desktop game export requires an AdaScript project."
    case requiresStudio = "Install or update standalone Ada Studio for this platform to export this game."
    case invalidOutput = "Choose an export location outside the project contents."
    case unmanagedOutput = "This folder is not a desktop game export. Choose a different export location."
    case invalidGameFile = "A game file is outside the project or uses a symbolic link."
    case incompatibleGame = "This desktop game export is incomplete or was built with an incompatible player."

    var errorDescription: String? { rawValue }

    static func validateOtherPlatform(at root: URL) async throws {
        if try EditorNativeExtensions.hasEnabled(in: root) {
            let message = await L10n.text(EditorNativeExtensions.Failure.unsupported.message)
            throw EditorPreviewBuildFailure(message: message)
        }
    }
}

#if os(Windows) || os(Linux)
/// Packages the game-only role of standalone Studio with a portable AdaScript project.
actor EditorDesktopGameExport {
    #if os(Linux)
        static let destination = AdaProjectRunDestination.linux
        static let platform = EditorNativeExtensions.Platform.linuxX64
        static let destinationName = "Linux"
        private static let marker = "ada-linux-game.json"
        private static let executableName = "AdaGame"
        private static let runtimeLibrary = "lib/libswiftCore.so"
    #else
        static let destination = AdaProjectRunDestination.windows
        static let platform = EditorNativeExtensions.Platform.windowsX64
        static let destinationName = "Windows"
        private static let marker = "ada-windows-game.json"
        private static let executableName = "AdaGame.exe"
        private static let runtimeLibrary = "swiftCore.dll"
    #endif
    struct Manifest: Codable, Sendable {
        var version = 1
    }

    private struct StudioRelease: Decodable {
        let distribution: String
        let target: String?
        let platform: String?
        let architecture: String?

        var supportsExport: Bool {
            guard distribution == "standalone" else { return false }
            #if os(Linux)
            return platform == "linux" && architecture == "x86_64"
            #else
            return target == "x86_64-unknown-windows-msvc"
            #endif
        }
    }

    private static let packager = EditorDesktopGameExport()

    static func gameDirectory(in distribution: URL) -> URL {
        distribution.appendingPathComponent("Game", isDirectory: true)
    }

    static func manifest(in distribution: URL) throws -> Manifest? {
        let markerURL = distribution.appendingPathComponent(marker)
        guard FileManager.default.fileExists(atPath: markerURL.path) else {
            return nil
        }
        let values = try markerURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, let size = values.fileSize, size <= 1024,
              let manifest = try? JSONDecoder().decode(Manifest.self, from: Data(contentsOf: markerURL)),
              manifest.version == 1 else {
            throw EditorWindowsGameExportError.incompatibleGame
        }
        return manifest
    }

    static func export(project: AdaProject, at root: URL, to output: URL, studioExecutable: URL) async throws -> URL {
        try await packager.stageAndPublish(project: project, at: root, to: output, studioExecutable: studioExecutable)
    }

    private func stageAndPublish(project: AdaProject, at root: URL, to output: URL, studioExecutable: URL) throws -> URL {
        guard project.build.system.isAdaScript else { throw EditorWindowsGameExportError.requiresAdaScript }

        let files = FileManager.default
        let root = root.resolvingSymlinksInPath().standardizedFileURL
        // Windows may pass a short directory name, such as the default per-user temp path.
        // Resolve the Studio root before checking the runtime files relative to it.
        let studioRoot = studioExecutable.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let studioExecutable = studioRoot.appendingPathComponent(studioExecutable.lastPathComponent)
        let output = output.standardizedFileURL
        let parent = output.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let destination = parent.appendingPathComponent(output.lastPathComponent, isDirectory: true)
        let metadata = root.appendingPathComponent(ProjectSystem.metadataDirectoryName)
        guard !Self.contains(root, in: destination), !Self.contains(destination, in: metadata) else {
            throw EditorWindowsGameExportError.invalidOutput
        }
        try ProjectSystem.validateRunCompatibility(of: project, at: root, destination: Self.destination)
        let extensions = try EditorNativeExtensions.payload(in: root, needsApproval: true, platform: Self.platform)
        let context = project.scriptContext(platform: Self.destination.scriptPlatform, defaultConfiguration: .release)
        let artifact = try EditorAdaScriptProjectBuilder().prepare(
            project: project, at: root, nativeExtensions: extensions.declarations, context: context
        )
        try Self.verifyStudio(studioExecutable)
        try Task.checkCancellation()

        // A sibling keeps the final move on the same volume. Keep its extra path budget
        // small for SwiftPM resources and dependency notices on Windows.
        let stage = Self.transactionDirectory(in: parent, prefix: ".s-")
        try files.createDirectory(at: parent, withIntermediateDirectories: true)
        try files.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: stage) }
        try Self.copyRuntime(from: studioExecutable, to: stage)
        let game = Self.gameDirectory(in: stage)
        let runtimeNames = try EditorNativeExtensions.runtimeLibraryNames(in: stage)
        try EditorNativeExtensions.checkRuntimeFilenames(extensions, runtimeNames: runtimeNames)
        let nativePackages = extensions.managedIDs.map {
            root.appendingPathComponent(EditorNativeExtensions.directoryName).appendingPathComponent($0, isDirectory: true)
        }
        let selection = root.appendingPathComponent(EditorNativeExtensions.indexPath)
        try Self.copyProject(
            project, artifact: artifact, at: root, to: game, excluding: [stage, destination, selection], nativePackages: nativePackages
        )
        _ = try extensions.stage(in: game)
        let stagedProject = try ProjectSystem.loadProject(at: game)
        _ = try EditorAdaScriptProjectBuilder().prepare(project: stagedProject, at: game, context: context)
        try JSONEncoder().encode(Manifest()).write(to: stage.appendingPathComponent(Self.marker))
        try Task.checkCancellation()
        try Self.publish(stage, at: destination)
        return destination
    }

    private static func verifyStudio(_ executable: URL) throws {
        let files = FileManager.default
        let root = executable.deletingLastPathComponent()
        let releasePath = root.appendingPathComponent("release.json")
        guard let receipt = try? JSONDecoder().decode(StudioRelease.self, from: Data(contentsOf: releasePath)),
              receipt.supportsExport,
              files.fileExists(atPath: executable.path),
              files.fileExists(atPath: root.appendingPathComponent("AdaEditor_AdaEditor.resources/Assets").path),
              files.fileExists(atPath: root.appendingPathComponent("AdaEngine_AdaRender.resources").path),
              files.fileExists(atPath: root.appendingPathComponent(runtimeLibrary).path) else {
            throw EditorWindowsGameExportError.requiresStudio
        }
    }

    private static func copyRuntime(from executable: URL, to stage: URL) throws {
        let files = FileManager.default
        let runtimeRoot = executable.deletingLastPathComponent()
        try files.copyItem(at: executable, to: stage.appendingPathComponent(executableName))
        let children = try files.contentsOfDirectory(at: runtimeRoot, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        for file in children {
            try Task.checkCancellation()
            let name = file.lastPathComponent
            if file.pathExtension.lowercased() == "dll" || name.hasPrefix("LICENSE") {
                try copyFile(file, in: runtimeRoot, to: stage.appendingPathComponent(name))
            } else if file.pathExtension.lowercased() == "resources" || name == "ThirdPartyNotices" || (platform == .linuxX64 && name == "lib") {
                try copyTree(file, in: runtimeRoot, to: stage.appendingPathComponent(name), excluding: [])
            }
        }
        #if os(Linux)
        let script = """
        #!/usr/bin/env bash
        set -euo pipefail
        root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
        export LD_LIBRARY_PATH="$root/lib"
        exec "$root/AdaGame" "$@"
        """
        let launcher = stage.appendingPathComponent("ada-game")
        try script.write(to: launcher, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcher.path)
        #endif
    }

    private static func copyProject(
        _ project: AdaProject,
        artifact: EditorAdaScriptProjectBuildArtifact,
        at root: URL,
        to game: URL,
        excluding: [URL],
        nativePackages: [URL]
    ) throws {
        let files = FileManager.default
        var portable = project
        let context = artifact.scenePlayRuntime.buildContext
        portable.build.configuration = context.configuration.rawValue
        portable.paths.sources = "PlayerSources"
        portable.paths.build = nil
        portable.paths.generated = nil
        portable.paths.run = AdaProjectRunPaths()
        portable.run = AdaProjectRun(destination: Self.destination)
        portable.editor = AdaProjectEditor()
        portable.ai = AdaProjectAI()
        portable.build.includedFiles = []
        portable.build.excludedFiles = []
        portable.buildTargets = []
        portable.activeBuildTargetID = nil
        if portable.project.bundleIdentifier == nil, portable.project.id == nil {
            portable.project.id = try EditorProjectStorageIdentity.resolve(project, nativeFallback: true)
        }

        let sources = game.appendingPathComponent("PlayerSources")
        try files.createDirectory(at: sources, withIntermediateDirectories: true)
        let generatedExtensionPaths = artifact.nativeExtensions.modulePaths
        for source in artifact.sources where !generatedExtensionPaths.contains(source.path) {
            try Task.checkCancellation()
            // Both relative imports and @library imports resolve from these module paths.
            let path = try AdaScriptModulePaths.canonicalSourcePath(source.path)
            let file = sources.appendingPathComponent(path).standardizedFileURL
            guard path == source.path, !path.contains(":"), !path.contains("\0"),
                  contains(file, in: sources), file != sources else { throw EditorWindowsGameExportError.invalidGameFile }
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(source.source.utf8).write(to: file, options: .withoutOverwriting)
        }

        let assetRoots = Set([project.paths.assets ?? "Assets"] + project.paths.resourceRoots)
        for path in assetRoots.sorted() {
            let source = root.appendingPathComponent(path).standardizedFileURL
            guard !nativePackages.contains(where: { contains(source, in: $0) }), files.fileExists(atPath: source.path) else { continue }
            let destination = game.appendingPathComponent(path)
            try copyTree(source, in: root, to: destination, excluding: excluding + nativePackages)
            try context.selectScriptResources(in: destination)
        }
        if let entry = project.runtime.entry.scene, !files.fileExists(atPath: game.appendingPathComponent(entry).path) {
            let destination = game.appendingPathComponent(entry)
            try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try copyFile(root.appendingPathComponent(entry), in: root, to: destination)
        }
        let metadata = ProjectSystem.metadataURL(forProjectAt: game)
        try files.createDirectory(at: metadata.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ProjectSystem.validate(portable)
        try JSONEncoder().encode(portable).write(to: metadata)
    }

    private static func copyFile(_ file: URL, in root: URL, to destination: URL) throws {
        let source = file.standardizedFileURL
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard contains(source, in: root.standardizedFileURL), source.resolvingSymlinksInPath() == source,
              values.isRegularFile == true, values.isSymbolicLink != true else { throw EditorWindowsGameExportError.invalidGameFile }
        try FileManager.default.copyItem(at: source, to: destination)
    }

    private static func copyTree(_ source: URL, in root: URL, to destination: URL, excluding: [URL]) throws {
        let source = source.standardizedFileURL
        guard contains(source, in: root.standardizedFileURL), source.resolvingSymlinksInPath() == source,
              !excluding.contains(where: { contains(source, in: $0) }) else { throw EditorWindowsGameExportError.invalidGameFile }
        let files = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let children = files.enumerator(at: source, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles) else {
            throw EditorWindowsGameExportError.invalidGameFile
        }
        try files.createDirectory(at: destination, withIntermediateDirectories: true)
        for case let file as URL in children {
            try Task.checkCancellation()
            if excluding.contains(where: { contains(file, in: $0) }) {
                children.skipDescendants()
                continue
            }
            let values = try file.resourceValues(forKeys: keys)
            guard values.isSymbolicLink != true, file.resolvingSymlinksInPath().path == file.standardizedFileURL.path else {
                throw EditorWindowsGameExportError.invalidGameFile
            }
            let path = file.pathComponents.dropFirst(source.pathComponents.count).joined(separator: "/")
            let target = destination.appendingPathComponent(path)
            if values.isDirectory == true {
                try files.createDirectory(at: target, withIntermediateDirectories: true)
            } else if !files.fileExists(atPath: target.path) {
                try copyFile(file, in: root, to: target)
            }
        }
    }

    private static func contains(_ url: URL, in root: URL) -> Bool {
        url.pathComponents.map { $0.lowercased() }.starts(with: root.pathComponents.map { $0.lowercased() })
    }

    private static func publish(_ stage: URL, at output: URL) throws {
        let files = FileManager.default
        let backup = transactionDirectory(in: output.deletingLastPathComponent(), prefix: ".b-")
        let replacing = files.fileExists(atPath: output.path)
        if replacing {
            guard output.resolvingSymlinksInPath().path == output.path, try manifest(in: output) != nil else {
                throw EditorWindowsGameExportError.unmanagedOutput
            }
            try files.moveItem(at: output, to: backup)
        }
        do {
            try files.moveItem(at: stage, to: output)
        } catch {
            if replacing { try? files.moveItem(at: backup, to: output) }
            throw error
        }
        if replacing { try? files.removeItem(at: backup) }
    }

    private static func transactionDirectory(in parent: URL, prefix: String) -> URL {
        parent.appendingPathComponent(prefix + UUID().uuidString.prefix(8), isDirectory: true)
    }
}

#if os(Windows)
typealias EditorWindowsGameExport = EditorDesktopGameExport
#endif
#endif
