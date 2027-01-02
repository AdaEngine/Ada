import Foundation

protocol AdaScriptProjectBuildTarget: Decodable {
    var id: String { get }
    var build: AdaScriptProjectSettings.Build { get }
}

/// The part of a Studio project consumed outside the editor (tools, tests and language service).
/// Inputs and project filters are always relative to the project root.
public struct AdaScriptProjectSettings: Sendable {
    public struct Build: Decodable, Sendable {
        private(set) var system: String?
        public private(set) var adaScriptContracts: AdaScriptContractMode?
        public private(set) var adaScriptTypeChecking: AdaScriptTypeCheckingMode?
        public private(set) var adaScriptDefines: [String]?
        private var configurationValue: String?
        private(set) var includedFiles: [String]?
        private(set) var excludedFiles: [String]?

        private enum CodingKeys: String, CodingKey {
            case system, adaScriptContracts, adaScriptTypeChecking, adaScriptDefines, includedFiles, excludedFiles
            case configurationValue = "configuration"
        }

        public var configuration: AdaScriptBuildContext.Configuration? {
            configurationValue.flatMap(AdaScriptBuildContext.Configuration.init(projectValue:))
        }

        public func includes(_ path: String) -> Bool {
            func matches(_ entry: String) -> Bool {
                let prefix = entry.hasSuffix("/") ? String(entry.dropLast()) : entry
                return path == prefix || path.hasPrefix(prefix + "/")
            }
            return (includedFiles?.isEmpty != false || includedFiles?.contains(where: matches) == true)
                && excludedFiles?.contains(where: matches) != true
        }
    }

    private struct Metadata: Decodable {
        struct Run: Decodable { let destination: String? }
        struct Paths: Decodable { let sources: String? }
        struct Target: AdaScriptProjectBuildTarget {
            let id: String
            let build: Build
            let run: Run?
        }

        let paths: Paths?
        let build: Build?
        let run: Run?
        let activeBuildTargetID: String?
        let buildTargets: [Target]?
    }

    public let sourceRoot: String
    public let build: Build
    public let platform: AdaScriptPlatform

    public static func load(at directory: URL) throws -> Self? {
        let url = directory.appendingPathComponent(".ada/project.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return try Self(data: Data(contentsOf: url))
    }

    public init(data: Data) throws {
        let metadata = try JSONDecoder().decode(Metadata.self, from: data)
        let selected = try Self.selectedTarget(
            id: metadata.activeBuildTargetID, in: metadata.buildTargets ?? [], base: metadata.build
        )
        let root = metadata.paths?.sources ?? "Sources"
        guard !root.isEmpty, !root.contains("\\"), !root.contains(":"), !root.contains("\0"),
              root.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw Self.invalid("Invalid AdaScript source directory.")
        }
        sourceRoot = root
        build = selected?.build ?? metadata.build ?? Build()
        let destination = selected?.run?.destination ?? metadata.run?.destination ?? "macos"
        switch destination {
        case "ipados": platform = .iOS
        default:
            guard let match = AdaScriptPlatform.allCases.first(where: { $0.rawValue.lowercased() == destination }) else {
                throw Self.invalid("Unknown run destination '\(destination)'.")
            }
            platform = match
        }
    }

    /// Check every named build before projecting the active one, matching Studio's project loader.
    static func selectedTarget<Target: AdaScriptProjectBuildTarget>(
        id: String?, in targets: [Target], base: Build?
    ) throws -> Target? {
        try AdaScriptBuildContext(defines: base?.adaScriptDefines ?? []).validate()
        if targets.isEmpty && id == nil {
            return nil
        }
        var ids = Set<String>()
        for target in targets {
            guard !target.id.isEmpty, ids.insert(target.id).inserted else {
                throw invalid("Build target IDs must be unique and nonempty.")
            }
            try AdaScriptBuildContext(defines: target.build.adaScriptDefines ?? []).validate()
        }
        guard let selected = targets.first(where: { $0.id == id }) else {
            throw invalid("Select an existing build target in activeBuildTargetID.")
        }
        return selected
    }

    public func context(
        configuration: AdaScriptBuildContext.Configuration? = nil,
        target: AdaScriptEnvironment? = nil
    ) -> AdaScriptBuildContext {
        .init(
            configuration: configuration ?? build.configuration ?? .debug,
            defines: build.adaScriptDefines ?? [],
            target: target ?? .studioDestination(platform)
        )
    }

    public func includesTestSource(_ path: String) -> Bool {
        if path.hasPrefix(sourceRoot + "/") {
            return build.includes(path)
        }
        return path.hasPrefix("Tests/")
    }

    private static func invalid(_ reason: String) -> AdaScriptConditionDiagnostic {
        let start = AdaScriptSourcePosition(line: 0, utf16Column: 0)
        return .init(path: ".ada/project.json", range: .init(start: start, end: start), message: reason)
    }
}

extension AdaScriptEnvironment {
    /// Match the native game package and Tools/Apple/build.py deployment targets.
    public static func studioDestination(
        _ platform: AdaScriptPlatform, engineVersion: AdaScriptVersion? = .engineRelease
    ) -> Self {
        let minimum: AdaScriptVersion?
        switch platform {
        case .macOS: minimum = .init(15)
        case .iOS: minimum = .init(18)
        case .visionOS: minimum = .init(26)
        case .tvOS, .watchOS, .web, .android, .linux, .windows: minimum = nil
        }
        return .init(platform: platform, osVersion: minimum, engineVersion: engineVersion)
    }
}
