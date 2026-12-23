#if os(macOS)
import Foundation
import Observation

struct EditorAppleDestination: Codable, Equatable, Identifiable, Sendable {
    enum Platform: String, Codable, Sendable, CaseIterable {
        case macOS, iOS, visionOS
        func supports(_ version: String) -> Bool {
            guard let major = Int(version.prefix(while: \.isNumber)) else {
                return true
            }
            return major >= (self == .visionOS ? 26 : 18)
        }

        var buildPlatform: EditorBuildPlatform {
            switch self {
            case .iOS: .iOS
            case .visionOS: .xr
            case .macOS: .macOS
            }
        }
        var editor: EditorRunDestination {
            switch self {
            case .iOS: .iPadOS
            case .visionOS: .visionOS
            case .macOS: .macOS
            }
        }
    }
    enum Kind: String, Codable, Sendable { case local, device, simulator, buildDevice, buildSimulator }
    let platform: Platform
    let kind: Kind
    let udid: String
    var name: String
    var version = ""
    var available = true
    var wireless = false
    var id: String { "\(platform.rawValue)/\(kind.rawValue)/\(udid)" }
    var buildOnly: Bool { kind == .buildDevice || kind == .buildSimulator }
    var simulated: Bool { kind == .simulator || kind == .buildSimulator }
    var sdk: String {
        if platform == .visionOS {
            return simulated ? "xrsimulator" : "xros"
        }
        return simulated ? "iphonesimulator" : "iphoneos"
    }
    var title: String { version.isEmpty ? name : "\(name) \(version)" }
    var icon: String {
        if buildOnly {
            return "\u{E869}"
        }
        switch platform {
        case .macOS: return "\u{E31E}"
        case .visionOS: return "\u{F4C5}"
        case .iOS: return name.contains("iPad") ? "\u{E32F}" : "\u{E325}"
        }
    }
    static let mac = Self(platform: .macOS, kind: .local, udid: "local", name: "My Mac")

    @MainActor var displayName: String {
        buildOnly || kind == .local ? L10n.tr(name) : name
    }

    @MainActor func matches(_ text: String) -> Bool {
        let terms = "\(platform.rawValue) \(displayName) \(title) \(kind.rawValue) \(udid)"
        return text.split(whereSeparator: \.isWhitespace).allSatisfy { terms.localizedCaseInsensitiveContains(String($0)) }
    }

    static func parseSimulators(_ data: Data, platform: Platform) throws -> [Self] {
        struct Record: Decodable { let udid, name: String; let isAvailable: Bool }
        struct Response: Decodable { let devices: [String: [Record]] }
        let prefix = "com.apple.CoreSimulator.SimRuntime." + (platform == .visionOS ? "xrOS-" : "iOS-")
        let devices = try JSONDecoder().decode(Response.self, from: data).devices
        return devices.flatMap { runtime, group -> [Self] in
            guard runtime.hasPrefix(prefix) else {
                return []
            }
            let version = runtime.dropFirst(prefix.count).replacingOccurrences(of: "-", with: ".")
            return group.filter(\.isAvailable).map {
                Self(platform: platform, kind: .simulator, udid: $0.udid, name: $0.name, version: version, available: platform.supports(version))
            }
        }
    }

    static func parseHardware(_ data: Data, platform: Platform) throws -> [Self] {
        struct Device: Decodable {
            let platform, name, identifier: String
            let simulator, available: Bool
            let interface, operatingSystemVersion: String?
        }
        let expected = platform == .visionOS ? "com.apple.platform.xros" : "com.apple.platform.iphoneos"
        return try JSONDecoder().decode([Device].self, from: data).compactMap {
            guard !$0.simulator, $0.platform == expected, !$0.identifier.isEmpty else {
                return nil
            }
            let version = String(($0.operatingSystemVersion ?? "").prefix { $0.isNumber || $0 == "." })
            return Self(
                platform: platform,
                kind: .device,
                udid: $0.identifier,
                name: $0.name,
                version: version,
                available: $0.available && platform.supports(version),
                wireless: $0.interface == "network"
            )
        }
    }
}

struct EditorAppleTools: Sendable {
    let runner: any EditorProcessRunning
    let environment: [String: String]

    func run(
        _ arguments: [String],
        at root: URL = FileManager.default.temporaryDirectory,
        executable: String = "/usr/bin/xcrun"
    ) async throws -> String {
        try Task.checkCancellation()
        var commandEnvironment = environment
        commandEnvironment.removeValue(forKey: "SDKROOT")
        commandEnvironment.removeValue(forKey: "DEVELOPMENT_TEAM")
        let result = await runner.run(.init(
            executablePath: executable,
            arguments: arguments,
            workingDirectory: root,
            environment: commandEnvironment,
            captureLimit: 2_000_000,
            superviseProcessTree: true
        ))
        try Task.checkCancellation()
        guard result.succeeded else {
            let log = result.combinedOutput
            let errors = log.split(separator: "\n").filter { $0.contains("error:") }.prefix(4).joined(separator: "\n")
            throw EditorPreviewBuildFailure(message: errors.isEmpty ? String(log.suffix(3000)) : String(errors.prefix(2400)) + "\n" + log.suffix(600))
        }
        return result.standardOutput
    }

    func discover(_ platform: EditorAppleDestination.Platform, devices: Bool) async throws -> [EditorAppleDestination] {
        if devices {
            let json = try await run(["xcdevice", "list", "--timeout", "4"])
            return try EditorAppleDestination.parseHardware(Data(json.utf8), platform: platform)
        }
        let json = try await run(["simctl", "list", "devices", "available", "--json"])
        return try EditorAppleDestination.parseSimulators(Data(json.utf8), platform: platform)
    }
}

@MainActor @Observable
final class EditorAppleDestinations {
    typealias Target = EditorAppleDestination
    private(set) var selected: Target?
    private(set) var targets: [Target] = [.mac]
    private(set) var recent: [String] = []
    private(set) var pending = 0
    private(set) var failed = false
    private var selectionKey = ""
    private var recentKey = ""
    private var generation = UUID()
    private var discovery: Task<Void, Never>?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func restore(project: String, configuration: String?) {
        recentKey = "Studio.RecentDestinations." + project
        selectionKey = "Studio.AppleDestination." + project + "/" + (configuration ?? "")
        recent = defaults.stringArray(forKey: recentKey) ?? []
        selected = defaults.data(forKey: selectionKey).flatMap { try? JSONDecoder().decode(Target.self, from: $0) }
    }

    func choose(_ target: Target?) {
        selected = target
        guard !selectionKey.isEmpty else {
            return
        }
        defaults.set(target.flatMap { try? JSONEncoder().encode($0) }, forKey: selectionKey)
        if let target, !target.buildOnly {
            recent = Array(([target.id] + recent.filter { $0 != target.id }).prefix(5))
            defaults.set(recent, forKey: recentKey)
        }
    }

    func clearRecent() {
        recent = []
        defaults.removeObject(forKey: recentKey)
    }

    func refresh() {
        discovery?.cancel()
        let token = UUID()
        generation = token
        let config = EditorBuildExportConfiguration.load()
        failed = false
        pending = 6
        discovery = Task { [weak self] in
            await withTaskGroup(of: (Target.Platform, Target.Kind, [Target]?).self) { group in
                for platform in [Target.Platform.iOS, .visionOS] {
                    var env = config.environment(for: platform.buildPlatform)
                    env.removeValue(forKey: "SDKROOT")
                    let tools = EditorAppleTools(runner: EditorProcessRunner(), environment: env)
                    for kind in [Target.Kind.simulator, .device, .buildDevice] {
                        group.addTask {
                            if kind == .buildDevice {
                                var builds = [Target]()
                                for type in [Target.Kind.buildDevice, .buildSimulator] {
                                    let target = Target(
                                        platform: platform,
                                        kind: type,
                                        udid: "generic",
                                        name: "Any \(platform.rawValue) " + (type == .buildDevice ? "Device" : "Simulator")
                                    )
                                    if (try? await tools.run(["--sdk", target.sdk, "--show-sdk-path"])) != nil { builds.append(target) }
                                }
                                return (platform, kind, builds.isEmpty ? nil : builds)
                            }
                            return (platform, kind, try? await tools.discover(platform, devices: kind == .device))
                        }
                    }
                }
                for await (platform, kind, batch) in group {
                    guard let self, self.generation == token else {
                        return
                    }
                    self.pending -= 1
                    self.failed = self.failed || batch == nil
                    self.targets.removeAll { $0.platform == platform && ($0.kind == kind || (kind == .buildDevice && $0.buildOnly)) }
                    for row in batch ?? [] where !self.targets.contains(where: { $0.id == row.id }) {
                        self.targets.append(row)
                    }
                    if let selected = self.selected, selected.platform == platform,
                       selected.kind == kind || (kind == .buildDevice && selected.buildOnly) {
                        if let current = self.targets.first(where: { $0.id == selected.id }) {
                            self.selected = current
                        } else {
                            self.selected?.available = false
                        }
                    }
                }
            }
        }
    }
}
#endif
