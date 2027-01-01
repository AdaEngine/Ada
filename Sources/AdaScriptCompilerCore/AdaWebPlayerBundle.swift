import Foundation

/// Assembles a static web directory using an already compiled player. Uses Foundation only, including on iPadOS.
/// The caller may ZIP the resulting directory with index.html at the archive root.
public enum AdaWebPlayerBundle {
    public static func assemble(
        template: URL,
        project directory: URL,
        output: URL,
        configuration: AdaScriptBuildContext.Configuration? = nil,
        report: (AdaScriptConditionDiagnostic) -> Void = { _ in }
    ) throws {
        let fileManager = FileManager.default
        var project = try AdaWebPlayerProject.load(at: directory)
        let descriptorURL = template.appendingPathComponent("ada-web-player.json")
        let descriptor = try fileManager.fileExists(atPath: descriptorURL.path)
            ? JSONDecoder().decode(PlayerDescriptor.self, from: Data(contentsOf: descriptorURL)) : nil
        let context = project.buildContext(
            configuration: configuration, engineVersion: descriptor?.engineVersion.flatMap(AdaScriptVersion.init)
        )
        let sources = try project.prepare(project.sources, at: directory, context: context, report: report)
        project.sources = sources.map(\.path)
        project.configuration = context.configuration
        try project.validate()
        if project.entryScene == nil {
            guard
                try AdaScriptSchemaParser.parse(sources: sources).isEmpty,
                try AdaScriptSchemaParser.parseSystemCapabilities(sources: sources).isEmpty
            else {
                throw AdaWebPlayerProjectError.invalid("This Web Player profile supports views without ECS systems or custom native data.")
            }
            guard try AdaScriptSchemaParser.parseViews(sources: sources).contains(where: { $0.id == project.entryView }) else {
                throw AdaWebPlayerProjectError.invalid("Entry view '\(project.entryView)' was not found.")
            }
        }
        guard let descriptor, descriptor.runtimeAPI >= project.runtimeAPI,
            descriptor.profile == project.profile || descriptor.profile == "universal" else {
            throw AdaWebPlayerProjectError.invalid("The player template is incompatible with this project's runtime API or profile.")
        }
        let hostFiles = descriptor.windowingHost == "mado" ? ["mado-runtime.js"] : []
        for path in ["index.html", "main.js", "AdaWebPlayer.wasm", "runtime.mjs", "bridge-js.js", "browser-wasi-shim/dist/index.js"] + hostFiles {
            guard fileManager.fileExists(atPath: template.appendingPathComponent(path).path) else {
                throw AdaWebPlayerProjectError.invalid("Incomplete Web Player template: missing \(path).")
            }
        }
        var resources = try JSONDecoder()
            .decode(
                [ResourceEntry].self,
                from: Data(contentsOf: template.appendingPathComponent("ada-resource-manifest.json"))
            )
        let templateRoot = template.resolvingSymlinksInPath().standardizedFileURL
        for resource in resources {
            let relativePath = resource.url.removingPercentEncoding ?? resource.url
            let resourceURL = templateRoot.appendingPathComponent(relativePath)
            let file = resourceURL.resolvingSymlinksInPath().standardizedFileURL
            guard
                file.path.hasPrefix(templateRoot.path + "/"),
                (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            else {
                throw AdaWebPlayerProjectError.invalid("Missing or invalid player resource: \(resource.url).")
            }
            if AdaWebLegacyShader.containsLegacySource(at: file, declaredExtension: resourceURL.pathExtension) {
                throw AdaWebPlayerProjectError.invalid("Player template contains a legacy shader at `\(relativePath)`. Re-export the player template.")
            }
        }
        try rejectLegacyTemplateFiles(in: templateRoot)
        guard
            !resources.contains(where: { $0.path == "game" || $0.path.hasPrefix("game/") || $0.path.hasPrefix("/game/") }),
            !fileManager.fileExists(atPath: template.appendingPathComponent("game").path)
        else {
            throw AdaWebPlayerProjectError.invalid("Expected a player template without embedded game content.")
        }
        guard !fileManager.fileExists(atPath: output.path) else {
            throw AdaWebPlayerProjectError.invalid("Export destination already exists: \(output.path).")
        }
        // copyItem fails on an existing destination; never overwrite a user's existing export.
        try fileManager.copyItem(at: template, to: output)
        var complete = false
        defer {
            if !complete {
                try? fileManager.removeItem(at: output)
            }
        }
        let game = output.appendingPathComponent("game", isDirectory: true)
        try fileManager.createDirectory(at: game, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(project).write(to: game.appendingPathComponent("project.json"))
        resources.append(ResourceEntry(path: "game/project.json", url: "game/project.json"))
        let adaSettings = directory.appendingPathComponent(".ada/project.json")
        if fileManager.fileExists(atPath: adaSettings.path) {
            try fileManager.copyItem(at: adaSettings, to: game.appendingPathComponent("runtime-settings.json"))
            resources.append(ResourceEntry(path: "game/runtime-settings.json", url: "game/runtime-settings.json"))
        }
        for source in sources {
            let destination = game.appendingPathComponent(source.path)
            try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try source.source.write(to: destination, atomically: true, encoding: .utf8)
            // Encode URL-sensitive characters while keeping the WASI path exactly equal to the source path.
            let path = "game/\(source.path)"
            let url = path.split(separator: "/")
                .map {
                    String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "?#%"))) ?? String($0)
                }
                .joined(separator: "/")
            resources.append(ResourceEntry(path: path, url: url))
        }
        func copyResource(_ path: String) throws {
            let source = try project.resourceURL(path, at: directory)
            let destination = game.appendingPathComponent(path)
            try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            if source.pathExtension.lowercased() == "ada" {
                try AdaScriptConditionalCompilation.resource(at: source, path: path, context: context).write(to: destination)
            } else {
                try fileManager.copyItem(at: source, to: destination)
            }
        }
        for path in project.files ?? [] {
            try copyResource(path)
            let resourcePath = "game/\(path)"
            let resourceURL = resourcePath.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "?#%"))) ?? resourcePath
            resources.append(ResourceEntry(path: resourcePath, url: resourceURL))
        }
        for asset in project.assets ?? [] {
            try copyResource(asset.path)
            // Audio is fetched on demand by Web Audio, not duplicated in WASI memory at startup.
            if asset.kind != .audio && asset.kind != .license {
                let path = "game/\(asset.path)"
                let url = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "?#%"))) ?? path
                resources.append(ResourceEntry(path: path, url: url))
            }
        }
        try encoder.encode(resources.sorted { $0.path < $1.path }).write(to: output.appendingPathComponent("ada-resource-manifest.json"))
        complete = true
    }

    private static func rejectLegacyTemplateFiles(in template: URL) throws {
        // The whole template is copied, including files outside the eager WASI resource manifest.
        guard let files = FileManager.default.enumerator(atPath: template.path) else {
            throw AdaWebPlayerProjectError.invalid("Unable to read the Web Player template.")
        }
        for case let path as String in files {
            let file = template.appendingPathComponent(path)
            let fileExtension = file.pathExtension.lowercased()
            guard AdaWebLegacyShader.extensions.contains(fileExtension) || AdaWebLegacyShader.containers.contains(fileExtension),
                try file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory != true,
                AdaWebLegacyShader.containsLegacySource(at: file, declaredExtension: fileExtension)
            else { continue }
            #if os(Windows)
                let relativePath = path.replacingOccurrences(of: "\\", with: "/")
            #else
                let relativePath = path
            #endif
            throw AdaWebPlayerProjectError.invalid("Player template contains a legacy shader at `\(relativePath)`. Re-export the player template.")
        }
    }

    private struct PlayerDescriptor: Decodable {
        let engineVersion: String?
        let runtimeAPI: Int
        let profile: String
        let windowingHost: String?
    }

    private struct ResourceEntry: Codable {
        let path: String
        let url: String
    }
}
