import Foundation

/// A product or platform version. Compare integer components, including trailing zeros.
public struct AdaScriptVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let major: UInt32
    public let minor: UInt32
    public let patch: UInt32

    public init(_ major: UInt32, _ minor: UInt32 = 0, _ patch: UInt32 = 0) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init?(_ text: String) {
        let parts = text.split(separator: ".", maxSplits: 3, omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else {
            return nil
        }
        var values: [UInt32] = [0, 0, 0]
        for (index, part) in parts.enumerated() {
            guard part.utf8.allSatisfy({ (48...57).contains($0) }), let value = UInt32(part) else {
                return nil
            }
            values[index] = value
        }
        self.init(values[0], values[1], values[2])
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }

    public var description: String {
        patch == 0 ? "\(major).\(minor)" : "\(major).\(minor).\(patch)"
    }

    /// The SDK packager reads the same immutable release as a player built from this checkout.
    public static let engineRelease = Self(0, 1, 0)
}

/// AdaScript spellings are case sensitive. Simulators use their simulated destination.
public enum AdaScriptPlatform: String, CaseIterable, Sendable {
    case macOS, iOS, tvOS, watchOS, visionOS
    case windows = "Windows"
    case linux = "Linux"
    case android = "Android"
    case web = "Web"

    public static var current: Self {
        #if os(WASI) || arch(wasm32)
        .web
        #elseif os(Android)
        .android
        #elseif os(Windows)
        .windows
        #elseif os(macOS)
        .macOS
        #elseif os(iOS)
        .iOS
        #elseif os(tvOS)
        .tvOS
        #elseif os(watchOS)
        .watchOS
        #elseif os(visionOS)
        .visionOS
        #else
        .linux
        #endif
    }

    var supportsVersions: Bool {
        switch self {
        case .macOS, .iOS, .tvOS, .watchOS, .visionOS: true
        case .windows, .linux, .android, .web: false
        }
    }
}

/// Only a tool, command or service script explicitly hosted by Studio has a Studio release.
public enum AdaScriptHost: Hashable, Sendable {
    case game
    case studio(version: AdaScriptVersion?)
}

/// Immutable facts for a single target or an executing module.
public struct AdaScriptEnvironment: Hashable, Sendable {
    public let platform: AdaScriptPlatform
    public let osVersion: AdaScriptVersion?
    public let engineVersion: AdaScriptVersion?
    public let host: AdaScriptHost

    public init(
        platform: AdaScriptPlatform = .current,
        osVersion: AdaScriptVersion? = nil,
        engineVersion: AdaScriptVersion? = .engineRelease,
        host: AdaScriptHost = .game
    ) {
        self.platform = platform
        self.osVersion = osVersion
        self.engineVersion = engineVersion
        self.host = host
    }
}

public struct AdaScriptBuildContext: Hashable, Sendable {
    public enum Configuration: String, Codable, Sendable {
        case debug, release

        public init?(projectValue: String) {
            self.init(rawValue: projectValue.lowercased())
        }

        public static var current: Self {
            #if DEBUG
            .debug
            #else
            .release
            #endif
        }
    }

    public let configuration: Configuration
    public let defines: Set<String>
    /// At compile time the OS version is the minimum deployment version of the destination.
    public let target: AdaScriptEnvironment

    public init(
        configuration: Configuration = .current,
        defines: [String] = [],
        target: AdaScriptEnvironment = .init()
    ) {
        self.configuration = configuration
        self.defines = Set(defines)
        self.target = target
    }

    public func validate(path: String = ".ada/project.json") throws(AdaScriptConditionDiagnostic) {
        for name in defines.sorted() where !Self.isFlag(name) || ["DEBUG", "RELEASE", "os", "available"].contains(name) {
            let start = AdaScriptSourcePosition(line: 0, utf16Column: 0)
            throw .init(path: path, range: .init(start: start, end: start), message: "Invalid or reserved build.adaScriptDefines flag '\(name)'")
        }
    }

    static func isFlag(_ name: String) -> Bool {
        func isLetter(_ byte: UInt8) -> Bool { byte == 95 || (65...90).contains(byte) || (97...122).contains(byte) }
        guard let first = name.utf8.first, isLetter(first) else {
            return false
        }
        return name.utf8.dropFirst().allSatisfy { isLetter($0) || (48...57).contains($0) }
    }

    func contains(_ flag: String) -> Bool {
        switch flag {
        case "DEBUG": configuration == .debug
        case "RELEASE": configuration == .release
        default: defines.contains(flag)
        }
    }
}

public struct AdaScriptConditionDiagnostic: LocalizedError, Hashable, Sendable, CustomStringConvertible {
    public enum Severity: Sendable { case error, warning }
    public let path: String
    public let range: AdaScriptSourceRange
    public let message: String
    public let severity: Severity

    public init(path: String, range: AdaScriptSourceRange, message: String, severity: Severity = .error) {
        self.path = path
        self.range = range
        self.message = message
        self.severity = severity
    }

    public var description: String {
        "\(path):\(range.start.line + 1):\(range.start.utf16Column + 1): \(severity): \(message)"
    }

    public var errorDescription: String? { description }

    public var finding: AdaScriptDraftAnalysis.Finding {
        .init(category: "condition", path: path, range: range, message: message, blocking: severity == .error, hint: "")
    }
}

struct AdaScriptRequirement: Hashable, Sendable {
    enum Subject: Hashable, Sendable {
        case engine, studio, os(AdaScriptPlatform)

        var isPlatform: Bool {
            if case .os = self {
                return true
            }
            return false
        }

        init?(_ name: String) {
            switch name {
            case "AdaEngine": self = .engine
            case "AdaStudio": self = .studio
            default:
                guard let platform = AdaScriptPlatform(rawValue: name), platform.supportsVersions else {
                    return nil
                }
                self = .os(platform)
            }
        }

        var name: String {
            switch self {
            case .engine: "AdaEngine"
            case .studio: "AdaStudio"
            case let .os(platform): platform.rawValue
            }
        }
    }

    let subject: Subject
    let minimum: AdaScriptVersion

    var guardText: String { "#available(\(subject.name), \(minimum), *)" }

    func isSatisfied(in facts: AdaScriptEnvironment) -> Bool {
        switch subject {
        case .engine:
            return facts.engineVersion.map { $0 >= minimum } ?? false
        case .studio:
            guard case let .studio(version) = facts.host else {
                return false
            }
            return version.map { $0 >= minimum } ?? false
        case let .os(platform):
            return facts.platform != platform || (facts.osVersion.map { $0 >= minimum } ?? false)
        }
    }

    func missingVersion(in target: AdaScriptEnvironment) -> Bool {
        switch subject {
        case .engine: target.engineVersion == nil
        case .studio: target.host == .studio(version: nil)
        case let .os(platform): target.platform == platform && target.osVersion == nil
        }
    }
}
