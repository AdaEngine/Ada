import Foundation

enum EditorNotificationSource: String, Codable, CaseIterable, Sendable {
    case studio = "Ada Studio"
    case agent = "Agent"
    case build = "Build"
    case test = "Tests"
    case project = "Project"
    case sourceControl = "Git"
    case catalog = "Agent Catalog"
}

enum EditorNotificationImportance: String, Codable, Sendable {
    case information, success, warning, error, attention
    var isPersistent: Bool { self == .warning || self == .error || self == .attention }
}

struct EditorNotificationAction: Codable, Equatable, Sendable {
    enum Destination: String, Codable, Sendable {
        case chat, build, tests, projectSettings, agentSettings, sourceControl, activity, cliInstall, cliSettings
    }
    var title: String
    var destination: Destination
    var projectID: String?
    var sessionID: String?
    var settingsPage: String?
}

struct EditorNotification: Codable, Equatable, Identifiable, Sendable {
    var id: String = UUID().uuidString
    var source: EditorNotificationSource
    var importance: EditorNotificationImportance
    var title: String
    var detail: String = ""
    var projectName: String?
    var operationID: String?
    var createdAt: Date = Date()
    var isRead = false
    var actions: [EditorNotificationAction] = []
    var requestsSystemDelivery = true
}

struct EditorNotificationPreferences: Codable, Equatable, Sendable {
    var systemEnabled = false
    var soundEnabled = true
    var enabledSources = Set(EditorNotificationSource.allCases)

    func shouldDeliver(_ notification: EditorNotification, applicationIsActive: Bool) -> Bool {
        systemEnabled && !applicationIsActive && notification.requestsSystemDelivery && enabledSources.contains(notification.source)
    }
}

struct EditorOperationActivity: Codable, Equatable, Identifiable, Sendable {
    enum State: String, Codable, Sendable {
        case running, needsAttention, completed, failed, cancelled, interrupted
        var isTerminal: Bool { self != .running && self != .needsAttention }
    }
    var id: String = UUID().uuidString
    var source: EditorNotificationSource
    var title: String
    var projectName: String?
    var action: EditorNotificationAction?
    var state: State = .running
    var detail: String = ""
    var completedUnits: Int64?
    var totalUnits: Int64?
    var startedAt: Date = Date()
    var updatedAt: Date?
    var finishedAt: Date?
    var backgroundStatus: String?

    func elapsedText(at now: Date = Date()) -> String {
        let seconds = Int(max(0, (finishedAt ?? now).timeIntervalSince(startedAt)))
        return seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    func systemSubtitle(at now: Date = Date()) -> String {
        let phase = state == .running ? detail : "\(state.rawValue.capitalized) · \(detail)"
        return "\(elapsedText(at: now)) · \(phase)"
    }

    var fractionCompleted: Double? {
        guard let completedUnits, let totalUnits, totalUnits > 0 else {
            return nil
        }
        return min(1, max(0, Double(completedUnits) / Double(totalUnits)))
    }
}

struct EditorNotificationSnapshot: Codable, Sendable {
    var activities: [EditorOperationActivity] = []
    var preferences = EditorNotificationPreferences()

    private enum PersistenceKey: String, CodingKey {
        case notifications, activities, preferences
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: PersistenceKey.self)
        // Older Studio builds expect this key when reopening the file.
        try values.encode([EditorNotification](), forKey: .notifications)
        try values.encode(activities, forKey: .activities)
        try values.encode(preferences, forKey: .preferences)
    }
}

actor EditorNotificationStore {
    let url: URL
    private var revision = -1

    init(url: URL) { self.url = url }

    func load() throws -> EditorNotificationSnapshot {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .init()
        }
        return try JSONDecoder().decode(EditorNotificationSnapshot.self, from: Data(contentsOf: url))
    }

    func save(_ snapshot: EditorNotificationSnapshot, revision: Int) throws {
        guard revision > self.revision else {
            return
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
        self.revision = revision
    }
}
