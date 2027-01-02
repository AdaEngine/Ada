#if os(macOS) && canImport(GravityAOT)
import AdaEngine
import Foundation

struct EditorAppleBuild: Sendable {
    typealias Target = EditorAppleDestination
    let tools: EditorAppleTools
    let target: Target
    let root: URL
    let project: AdaProject
    let engine: URL

    var bundleID: String {
        if let identifier = project.project.bundleIdentifier, !identifier.isEmpty {
            return identifier
        }
        let name = project.project.id ?? project.project.name ?? root.lastPathComponent
        return "org.adaengine.game." + String(name.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }, radix: 16)
    }

    /// Keep Xcode's derived products separate from each published export.
    func build() async throws -> URL {
        try await EditorWindowsGameExportError.validateOtherPlatform(at: root)
        let fm = FileManager.default
        guard bundleID.range(of: #"^[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+$"#, options: .regularExpression) != nil else {
            throw EditorPreviewBuildFailure(message: await L10n.tr("Set a valid bundle identifier in Project Settings."))
        }
        let stage = fm.temporaryDirectory.appendingPathComponent("studio-\(UUID().uuidString)")
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        let config = project.scriptContext().configuration == .release ? "Release" : "Debug"
        let team = tools.environment["DEVELOPMENT_TEAM"] ?? ""
        if target.kind == .device && team.isEmpty {
            throw EditorPreviewBuildFailure(message: await L10n.tr("Set your development team in Build & Export before running on a device."))
        }
        try await prepare(at: stage)
        let cache = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AdaStudio/Apple/\(bundleID)/\(target.sdk)")
        // A global -sdk would also cross-compile the host Swift macros.
        var args = [
            "xcodebuild", "-skipPackageUpdates", "-project", "StudioGame.xcodeproj", "-scheme", "StudioGame",
            "-configuration", config, "-derivedDataPath", cache.path,
            "-destination", destination, "build"
        ]
        if !target.simulated {
            if team.isEmpty { args += ["CODE_SIGNING_ALLOWED=NO"] } else { args += ["DEVELOPMENT_TEAM=\(team)", "-allowProvisioningUpdates"] }
        }
        _ = try await tools.run(args, at: stage)
        try Task.checkCancellation()
        let product = cache.appendingPathComponent("Build/Products/\(config)-\(target.sdk)/StudioGame.app")
        var output = root.appendingPathComponent("Exports/\(target.sdk)")
        if let directory = project.buildTargetExportSubdirectory { output.appendPathComponent(directory) }
        guard output.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(root.resolvingSymlinksInPath().standardizedFileURL.path + "/") else {
            throw CocoaError(.fileWriteNoPermission)
        }
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        let published = output.appendingPathComponent("StudioGame.app")
        let temporary = output.appendingPathComponent(".stage-\(UUID().uuidString).app")
        defer { try? fm.removeItem(at: temporary) }
        try fm.copyItem(at: product, to: temporary)
        try Task.checkCancellation()
        if fm.fileExists(atPath: published.path) {
            _ = try fm.replaceItemAt(published, withItemAt: temporary)
        } else {
            try fm.moveItem(at: temporary, to: published)
        }
        return published
    }

    var destination: String {
        let platform = target.platform.rawValue + (target.simulated ? " Simulator" : "")
        return target.buildOnly ? "generic/platform=\(platform)" : "platform=\(platform),id=\(target.udid)"
    }

    func prepare(at stage: URL) async throws {
        let fm = FileManager.default
        let assets = stage.appendingPathComponent("GameAssets")
        let original = root.appendingPathComponent(project.paths.assets ?? "Assets")
        try ProjectSystem.validateRunCompatibility(of: project, at: root, destination: target.platform.editor.adaProjectDestination)
        let context = project.scriptContext(
            platform: target.platform == .visionOS ? .visionOS : .iOS,
            engineVersion: EditorBuildSDK.release(at: engine)
        )
        let catalog = try EditorScriptableObjectCatalogLoader.load(project: project, at: root, context: context)
        let sources = catalog.playRuntime.sources
        let plugins = try EditorAdaScriptRuntimePluginResolver.resolve(
            project.runtime.plugins, platform: target.platform == .visionOS ? .visionOS : .iOS
        )
        try copyResources(from: original, to: assets)
        for folder in project.paths.resourceRoots where folder != (project.paths.assets ?? "Assets") {
            try copyResources(from: root.appendingPathComponent(folder), to: assets)
        }
        try context.selectScriptResources(in: assets)
        let name = project.project.displayName ?? project.project.name ?? root.lastPathComponent
        var arguments = [
            engine.appendingPathComponent("Tools/Apple/build.py").path,
            "--project", root.path, "--title", name, "--identifier", bundleID, "--sdk", target.sdk
        ]
        if let sdk = tools.environment["SDKROOT"], !sdk.isEmpty { arguments += ["--sdk-root", sdk] }
        let entry = project.runtime.entry.scene ?? ""
        let prefix = (project.paths.assets ?? "Assets") + "/"
        let scene = entry.hasPrefix(prefix) ? String(entry.dropFirst(prefix.count)) : entry
        let sidecar = String(assets.appendingPathComponent(scene).deletingPathExtension().path.dropFirst(assets.path.count + 1)) + ".spatial.json"
        let directory = assets.appendingPathComponent("Sources")
        for source in sources {
            let file = directory.appendingPathComponent(source.path).standardizedFileURL
            guard file.path.hasPrefix(directory.path + "/") else { throw CocoaError(.fileReadInvalidFileName) }
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try source.source.write(to: file, atomically: true, encoding: .utf8)
        }
        if target.platform == .visionOS && fm.fileExists(atPath: assets.appendingPathComponent(sidecar).path) {
            arguments += ["--spatial", sidecar]
        } else {
            let features = try await EditorAdaScriptNativeExporter.convertSceneAssets(
                at: assets, originalRoot: original, sources: sources, entry: assets.appendingPathComponent(scene)
            )
            try EditorAdaScriptNativeExporter.convertShaderGraphs(at: assets, originalRoot: original)
            try JSONEncoder().encode(project.inputActions).write(to: assets.appendingPathComponent("input-actions.json"))
            try JSONEncoder().encode(catalog.playRuntime.schemas).write(to: assets.appendingPathComponent("scriptable-types.json"))
            let source = try EditorAdaScriptNativeExporter.player(
                project: project,
                sources: sources,
                plugins: plugins,
                destination: .macOS,
                interpreted: true,
                usesCameraEffect: features.usesCameraEffect,
                appleApplication: true
            )
            let app = stage.appendingPathComponent("App")
            try fm.createDirectory(at: app, withIntermediateDirectories: true)
            try source.write(to: app.appendingPathComponent("Game.swift"), atomically: true, encoding: .utf8)
        }
        _ = try await tools.run(arguments, at: stage, executable: "/usr/bin/python3")
    }

    private func copyResources(from source: URL, to output: URL) throws {
        let fm = FileManager.default
        let path = source.resolvingSymlinksInPath().standardizedFileURL
        guard path.path.hasPrefix(root.resolvingSymlinksInPath().standardizedFileURL.path + "/"),
              let files = fm.enumerator(at: path, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: .skipsHiddenFiles)
        else { throw CocoaError(.fileReadNoPermission) }
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        for case let url as URL in files {
            try Task.checkCancellation()
            let flags = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard flags.isSymbolicLink != true else { throw CocoaError(.fileReadNoPermission) }
            guard flags.isRegularFile == true else { continue }
            let file = output.appendingPathComponent(String(url.path.dropFirst(path.path.count + 1)))
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: url, to: file)
        }
    }
}
#endif
