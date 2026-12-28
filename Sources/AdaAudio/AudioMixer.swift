import Foundation

/// Authored settings for the buses and snapshots of a game audio mixer.
public struct AudioMixerConfiguration: Codable, Equatable, Sendable {
    public static let masterID = "master"
    public static let assetPath = "@res://Audio/ProjectMixer.adamix"
    public static let relativeAssetPath = "Audio/ProjectMixer.adamix"

    public struct Settings: Codable, Equatable, Sendable {
        public var gainDecibels: Float
        public var isMuted: Bool
        public var lowPassCutoffHz: Float?
        public var lowPassBypassed: Bool?

        public init(gainDecibels: Float = 0, isMuted: Bool = false, lowPassCutoffHz: Float? = nil, lowPassBypassed: Bool? = nil) {
            self.gainDecibels = gainDecibels
            self.isMuted = isMuted
            self.lowPassCutoffHz = lowPassCutoffHz
            self.lowPassBypassed = lowPassBypassed
        }

        public var isLowPassEnabled: Bool { lowPassCutoffHz != nil && lowPassBypassed != true }

        var isValid: Bool {
            (-80...12).contains(gainDecibels) && (lowPassCutoffHz.map { (20...20_000).contains($0) } ?? true)
        }
    }

    public struct Bus: Codable, Equatable, Identifiable, Sendable {
        public let id: String
        public var name: String
        public var parent: String?
        public var settings: Settings

        public init(id: String, name: String, parent: String? = AudioMixerConfiguration.masterID, settings: Settings = .init()) {
            self.id = id
            self.name = name
            self.parent = parent
            self.settings = settings
        }
    }

    public struct Snapshot: Codable, Equatable, Identifiable, Sendable {
        public let id: String
        public var name: String
        public var settings: [String: Settings]

        public init(id: String, name: String, settings: [String: Settings]) {
            self.id = id
            self.name = name
            self.settings = settings
        }
    }

    public var version: Int
    public var buses: [Bus]
    public var snapshots: [Snapshot]
    /// Old identifiers mapped to the explicitly selected replacement bus.
    public var replacements: [String: String]?

    public init(buses: [Bus] = [.init(id: masterID, name: "Master", parent: nil)], snapshots: [Snapshot] = []) {
        self.version = 1
        self.buses = buses
        self.snapshots = snapshots
    }

    /// Resolves an authored source route, including an explicit replacement for a removed bus.
    public func resolvedBus(_ id: String?) -> String {
        guard let id else { return Self.masterID }
        return replacements?[id] ?? id
    }

    /// Removes a bus while preserving the routing of sources that reference it.
    public mutating func removeBus(_ id: String, replacingWith replacement: String) throws {
        guard id != Self.masterID, id != replacement, buses.contains(where: { $0.id == id }),
              buses.contains(where: { $0.id == replacement }) else { throw ValidationError.invalidBus(id) }
        var candidate = self
        candidate.buses.removeAll { $0.id == id }
        for index in candidate.buses.indices where candidate.buses[index].parent == id { candidate.buses[index].parent = replacement }
        var aliases = candidate.replacements ?? [:]
        for key in aliases.keys.filter({ aliases[$0] == id }) { aliases[key] = replacement }
        aliases[id] = replacement
        candidate.replacements = aliases
        for index in candidate.snapshots.indices {
            let old = candidate.snapshots[index].settings.removeValue(forKey: id)
            if candidate.snapshots[index].settings[replacement] == nil { candidate.snapshots[index].settings[replacement] = old }
        }
        _ = try candidate.routingOrder()
        self = candidate
    }

    public static var standard: Self {
        var mixer = Self()
        mixer.buses += [.init(id: "music", name: "Music"), .init(id: "sfx", name: "SFX"), .init(id: "ui", name: "UI")]
        return mixer
    }

    /// Validates values and returns buses with every parent placed before its children.
    public func routingOrder() throws -> [Bus] {
        guard version == 1, (1...128).contains(buses.count) else { throw ValidationError.unsupportedConfiguration }
        var byID: [String: Bus] = [:]
        for bus in buses {
            guard !bus.id.isEmpty, !bus.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  bus.settings.isValid, byID.updateValue(bus, forKey: bus.id) == nil else {
                throw ValidationError.invalidBus(bus.id)
            }
        }
        guard let master = byID[Self.masterID], master.parent == nil else { throw ValidationError.invalidBus(Self.masterID) }
        for bus in buses where bus.id != Self.masterID {
            guard let parent = bus.parent, byID[parent] != nil else { throw ValidationError.invalidBus(bus.id) }
        }
        for (alias, target) in replacements ?? [:] {
            guard !alias.isEmpty, byID[alias] == nil, byID[target] != nil else { throw ValidationError.invalidBus(alias) }
        }
        var ordered = [master]
        var visited: Set<String> = [Self.masterID]
        while ordered.count < buses.count {
            let count = ordered.count
            for bus in buses where !visited.contains(bus.id) {
                if let parent = bus.parent, visited.contains(parent) {
                    ordered.append(bus)
                    visited.insert(bus.id)
                }
            }
            guard ordered.count > count else { throw ValidationError.cyclicRouting }
        }
        var snapshotIDs = Set<String>()
        for snapshot in snapshots {
            guard !snapshot.id.isEmpty, !snapshot.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  snapshotIDs.insert(snapshot.id).inserted,
                  snapshot.settings.allSatisfy({ visited.contains($0.key) && $0.value.isValid }) else {
                throw ValidationError.invalidSnapshot(snapshot.id)
            }
        }
        return ordered
    }

    /// Captures the current authored settings of all buses.
    public func captureSnapshot(id: String, name: String) throws -> Snapshot {
        let order = try routingOrder()
        return Snapshot(id: id, name: name, settings: Dictionary(uniqueKeysWithValues: order.map { ($0.id, $0.settings) }))
    }

    public enum ValidationError: LocalizedError {
        case unsupportedConfiguration
        case invalidBus(String)
        case cyclicRouting
        case invalidSnapshot(String)

        public var errorDescription: String? {
            switch self {
            case .unsupportedConfiguration: "The mixer configuration version or bus count is unsupported."
            case let .invalidBus(id): "The settings or parent of audio bus '\(id)' are invalid."
            case .cyclicRouting: "Every audio bus must route to Master without a cycle."
            case let .invalidSnapshot(id): "The settings of audio snapshot '\(id)' are invalid."
            }
        }
    }
}

/// Linear peaks read from the mixer. Zero represents silence.
public struct AudioBusLevels: Codable, Equatable, Sendable {
    public let left: Float
    public let right: Float

    public init(left: Float, right: Float) {
        self.left = left
        self.right = right
    }
}

/// A snapshot's progress on the active game mixer. A value of `1` means applied.
public struct AudioMixerSnapshotStatus: Codable, Equatable, Sendable {
    public let id: String
    public let progress: Float

    public init(id: String, progress: Float) {
        self.id = id
        self.progress = progress
    }
}
