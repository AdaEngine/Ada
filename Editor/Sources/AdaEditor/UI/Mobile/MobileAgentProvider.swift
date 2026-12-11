enum MobileAgentProvider: String, Codable, Sendable {
    case ada
    case chatGPTPlan = "chatgpt-plan"
    case codex
    case api

    var usesCloudTransport: Bool { self == .ada || self == .chatGPTPlan }

    var sessionPrefix: String {
        switch self {
        case .ada: "cloud-"
        case .chatGPTPlan: "plan-"
        case .codex, .api: "session-"
        }
    }

    func ownsSession(_ id: String) -> Bool {
        if usesCloudTransport {
            return id.hasPrefix(sessionPrefix)
        }
        return !id.hasPrefix(Self.ada.sessionPrefix) && !id.hasPrefix(Self.chatGPTPlan.sessionPrefix)
    }
}
