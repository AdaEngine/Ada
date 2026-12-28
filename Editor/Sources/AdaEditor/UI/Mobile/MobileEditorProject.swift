import Foundation

struct MobileEditorProject: Codable, Identifiable, Hashable {
    let id: UUID
    var title: String
    var prompt: String?
    var lastOpenedAt: Date?

    /// Stable sorting preserves the order of the pre-recency project index.
    static func library(_ projects: [Self], matching query: String = "") -> [Self] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return projects
            .filter { term.isEmpty || $0.title.localizedCaseInsensitiveContains(term) }
            .sorted { ($0.lastOpenedAt ?? .distantPast) > ($1.lastOpenedAt ?? .distantPast) }
    }
}
