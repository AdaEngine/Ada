import AdaScriptCompilerCore
import AdaScripting
import Foundation
import Logging

extension AdaProjectBuild {
    func validateAdaScriptDefines(path: String = "build.adaScriptDefines") throws(ProjectSystemError) {
        do {
            try AdaScriptBuildContext(defines: adaScriptDefines).validate()
        } catch {
            throw .invalidField(path: path, message: error.message)
        }
    }
}

extension AdaProjectRunDestination {
    var scriptPlatform: AdaScriptPlatform {
        switch self {
        case .macOS: .macOS
        case .windows: .windows
        case .linux: .linux
        case .iPadOS: .iOS
        case .visionOS: .visionOS
        case .web: .web
        case .android: .android
        }
    }
}

extension AdaProject {
    /// Named targets have already projected their build and run settings onto this project.
    /// The invocation can override either value independently.
    func scriptContext(
        platform: AdaScriptPlatform? = nil,
        configuration: AdaScriptBuildContext.Configuration? = nil,
        defaultConfiguration: AdaScriptBuildContext.Configuration = .debug,
        engineVersion: AdaScriptVersion? = .engineRelease
    ) -> AdaScriptBuildContext {
        let platform = platform ?? run.destination.scriptPlatform
        let projectConfiguration = build.configuration.flatMap(AdaScriptBuildContext.Configuration.init(projectValue:))
        return .init(
            configuration: configuration ?? projectConfiguration ?? defaultConfiguration,
            defines: build.adaScriptDefines,
            target: .studioDestination(platform, engineVersion: engineVersion)
        )
    }
}

/// A tool follows the installed Studio release even when its project targets a different device.
enum EditorAdaScriptStudioHost {
    static let version: AdaScriptVersion? = {
        #if os(macOS) || os(Windows) || os(Linux)
        let release = EditorCLIResources.studioReleaseVersion()
        #else
        let release = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        #endif
        return release.flatMap(parseRelease)
    }()

    static func parseRelease(_ release: String) -> AdaScriptVersion? {
        guard let parts = releaseVersionParts(release),
              let major = UInt32(exactly: parts[0]), let minor = UInt32(exactly: parts[1]),
              let patch = UInt32(exactly: parts[2]) else {
            return nil
        }
        return AdaScriptVersion(major, minor, patch)
    }

    static func releaseVersionParts(_ version: String) -> [Int]? {
        let pattern = #"^(?:editor-)?v?([0-9]+\.[0-9]+(?:\.[0-9]+)?)(?:-[0-9]{8})?$"#
        guard version.range(of: pattern, options: .regularExpression) != nil,
              let numeric = version.range(of: #"[0-9]+\.[0-9]+(?:\.[0-9]+)?"#, options: .regularExpression) else { return nil }
        let fields = version[numeric].split(separator: ".")
        let components = fields.compactMap { Int($0) }
        guard components.count == fields.count, components.count == 2 || components.count == 3 else {
            return nil
        }
        return components.count == 2 ? components + [0] : components
    }

    static func select(
        _ sources: [AdaScriptCompilerSource], version: AdaScriptVersion? = Self.version
    ) throws -> [AdaScriptCompilerSource] {
        let context = AdaScriptBuildContext.studio(version: version)
        let selection = try AdaScriptConditionalCompilation(sources: sources, context: context)
        try AdaScriptAvailability.validate(selection, target: context.target) { issue in
            Logger(label: "AdaStudio.AdaScript").warning("\(issue.description)")
        }
        return selection.sources
    }
}

extension AdaScriptBuildContext {
    /// Select copies under an exporter's temporary resource directory before publication.
    func selectScriptResources(
        in staging: URL, report: (AdaScriptConditionDiagnostic) -> Void = { _ in }
    ) throws {
        guard try staging.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw CocoaError(.fileReadNoPermission)
        }
        let root = staging.resolvingSymlinksInPath().standardizedFileURL
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
        var pending = [root]
        while let directory = pending.popLast() {
            for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys) {
                let properties = try file.resourceValues(forKeys: Set(keys))
                if properties.isSymbolicLink == true { throw CocoaError(.fileReadNoPermission) }
                if properties.isDirectory == true {
                    pending.append(file)
                    continue
                }
                guard properties.isRegularFile == true, file.pathExtension.lowercased() == "ada" else { continue }
                guard file.resolvingSymlinksInPath().path.hasPrefix(root.path + "/") else {
                    throw CocoaError(.fileReadNoPermission)
                }
                let relative = String(file.path.dropFirst(root.path.count + 1))
                let data = try AdaScriptConditionalCompilation.resource(at: file, path: relative, context: self, report: report)
                try data.write(to: file, options: .atomic)
            }
        }
    }
}
