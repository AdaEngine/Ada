import Foundation
import PackagePlugin

@main
struct AdaScriptBuildPlugin: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) async throws -> [Command] {
        guard let sourceModule = target.sourceModule else {
            return []
        }

        let tool = try context.tool(named: "AdaScriptGeneratorTool")
        let scripts = sourceModule.sourceFiles
            .map(\.url)
            .filter { $0.pathExtension.lowercased() == "ada" }
            .sorted { $0.path < $1.path }
        let output = context.pluginWorkDirectoryURL.appendingPathComponent("AdaScriptPluginsGenerated.swift")

        let libraryInputs = libraryInputFiles(at: context.package.directoryURL)
        let projectSettings = context.package.directoryURL.appendingPathComponent(".ada/project.json")
        let schema = context.package.directoryURL.appendingPathComponent(".ada/swift-protocols.json")
        let projectInputs = [projectSettings, schema].filter { FileManager.default.fileExists(atPath: $0.path) }
        let buildArguments = buildArguments(for: target)

        return [
            .buildCommand(
                displayName: "Generate Ada script plugins for \(target.name)",
                executable: tool.url,
                arguments: [
                    "--output", output.path,
                    "--root", target.directoryURL.path,
                    "--module-name", target.name,
                    "--libraries-root", context.package.directoryURL.path
                ] + buildArguments + scripts.map(\.path),
                environment: [:],
                inputFiles: scripts + libraryInputs.sorted { $0.path < $1.path } + projectInputs,
                outputFiles: [output]
            )
        ]
    }

    /// A cross build can serialize the tool host's platform defines to the plugin.
    /// Explicit export and SDK settings take precedence and become command inputs.
    private func buildArguments(for target: Target) -> [String] {
        let engine = target.recursiveTargetDependencies.first { $0.name == "AdaEngine" } as? SwiftSourceModuleTarget
        let conditions = Set(engine?.compilationConditions ?? (target as? SwiftSourceModuleTarget)?.compilationConditions ?? [])
        let environment = ProcessInfo.processInfo.environment
        var result: [String] = []
        if conditions.contains("ADASCRIPT_BUILD_DEBUG") {
            result += ["--configuration", "debug"]
        } else if conditions.contains("ADASCRIPT_BUILD_RELEASE") {
            result += ["--configuration", "release"]
        } else if let value = environment["CONFIGURATION"]?.lowercased(), value == "debug" || value == "release" {
            result += ["--configuration", value]
        }
        let platforms = [
            ("MACOS", "macOS", "MACOSX_DEPLOYMENT_TARGET"),
            ("IOS", "iOS", "IPHONEOS_DEPLOYMENT_TARGET"),
            ("VISIONOS", "visionOS", "XROS_DEPLOYMENT_TARGET"),
            ("TVOS", "tvOS", "TVOS_DEPLOYMENT_TARGET"),
            ("WATCHOS", "watchOS", "WATCHOS_DEPLOYMENT_TARGET"),
            ("WINDOWS", "Windows", ""), ("LINUX", "Linux", ""),
            ("ANDROID", "Android", ""), ("WASM", "Web", "")
        ]
        let destination = exportPlatform(environment) ?? platforms.first(where: { conditions.contains($0.0) })?.1
        if let destination {
            result += ["--platform", destination]
            if let deployment = platforms.first(where: { $0.1 == destination })?.2, !deployment.isEmpty,
               let version = environment[deployment], !version.isEmpty {
                result += ["--minimum-version", version]
            }
        }
        return result
    }

    private func exportPlatform(_ environment: [String: String]) -> String? {
        if let value = environment["ADAENGINE_ADASCRIPT_PLATFORM"], !value.isEmpty {
            return value
        }
        if let web = environment["ADAENGINE_WEB_EXPORT"], ["1", "true", "yes", "on"].contains(web.lowercased()) {
            return "Web"
        }
        if environment["ADAENGINE_ANDROID"] == "1" {
            return "Android"
        }

        // Xcode supplies a platform name or an absolute SDK path, including on simulators.
        let sdk = environment["PLATFORM_NAME"] ?? environment["SDKROOT"] ?? ""
        let name = sdk.split(separator: "/").last?.lowercased() ?? ""
        if name.hasPrefix("iphone") {
            return "iOS"
        }
        if name.hasPrefix("xros") || name.hasPrefix("xrsimulator") {
            return "visionOS"
        }
        if name.hasPrefix("appletv") {
            return "tvOS"
        }
        if name.hasPrefix("watch") {
            return "watchOS"
        }
        if name.hasPrefix("macosx") {
            return "macOS"
        }
        return nil
    }

    private func libraryInputFiles(at packageURL: URL) -> [URL] {
        let libraryRoot = packageURL.appendingPathComponent(".ada")
        var libraryInputs: [URL] = []
        let lock = libraryRoot.appendingPathComponent("libraries.lock.json")
        if FileManager.default.fileExists(atPath: lock.path) {
            libraryInputs.append(lock)
            if let files = FileManager.default.enumerator(
                at: libraryRoot.appendingPathComponent("libraries"),
                includingPropertiesForKeys: [.isRegularFileKey]
            ) {
                for case let url as URL in files where url.pathExtension == "ada" {
                    libraryInputs.append(url)
                }
            }
        }
        return libraryInputs
    }
}
