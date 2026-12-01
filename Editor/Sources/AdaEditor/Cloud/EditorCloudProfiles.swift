import Foundation

/// Tokens stay in individually bounded entries in the platform credential store.
@MainActor
struct EditorCloudProfiles {
    struct Index: Codable {
        var ids: [UUID] = []
        var preferred: UUID?
    }

    let read: (String) throws -> Data?
    let write: (Data, String) throws -> Void
    let delete: (String) -> Void
    let scope: String
    let server: String
    private let legacyKey = "session"
    private var active: String { "selected." + scope }

    private var indexKey: String { "profiles." + scope }

    private func key(_ id: UUID) -> String { "profile." + scope + "." + id.uuidString.lowercased() }

    func index() throws -> Index {
        var result = try read(indexKey).map { try JSONDecoder().decode(Index.self, from: $0) } ?? Index()
        if let legacy = try selected(), let id = legacy["accountId"].string.flatMap(UUID.init(uuidString:)), !result.ids.contains(id) {
            result.ids.append(id)
        }
        return result
    }

    func selected() throws -> EditorCloudValue? {
        try credential(in: active) ?? credential(in: legacyKey)
    }

    func save(_ value: EditorCloudValue) throws {
        guard value["server"].string == server, let id = value["accountId"].string.flatMap(UUID.init(uuidString:)) else {
            throw EditorCloudAccount.CloudError.message("Ada Cloud returned an invalid account identifier.")
        }
        var state = try index()
        if let original = try selected(), let identifier = original["accountId"].string.flatMap(UUID.init(uuidString:)), identifier != id {
            try write(JSONEncoder().encode(original), key(identifier))
        }
        if !state.ids.contains(id) {
            guard state.ids.count < 24 else {
                throw EditorCloudAccount.CloudError.message("Too many saved Cloud accounts. Sign out of one first.")
            }
            state.ids.append(id)
        }
        let data = try JSONEncoder().encode(value)
        try write(data, key(id))
        try store(state)
        try activate(data)
    }

    /// Persist a consumed refresh token for its owner without changing a different active selection.
    func rotate(_ value: EditorCloudValue, replacing previous: EditorCloudValue) throws -> Bool {
        guard let id = previous["accountId"].string.flatMap(UUID.init(uuidString:)),
              value["accountId"].string == previous["accountId"].string, value["server"].string == server,
              try index().ids.contains(id) else { throw EditorAIError.sessionChanged }
        let selected = try selected()
        let stored = try read(key(id)).map { try JSONDecoder().decode(EditorCloudValue.self, from: $0) }
        guard selected == previous || stored == previous else { throw EditorAIError.sessionChanged }
        let data = try JSONEncoder().encode(value)
        try write(data, key(id))
        if selected == previous {
            try activate(data)
            return true
        }
        return false
    }

    func select(_ id: UUID) throws -> EditorCloudValue {
        if let value = try selected(), value["accountId"].string.flatMap(UUID.init(uuidString:)) == id {
            return value
        }
        guard let data = try read(key(id)), try index().ids.contains(id) else {
            throw EditorCloudAccount.CloudError.message("This account is not saved for the selected Ada Cloud server.")
        }
        let value = try JSONDecoder().decode(EditorCloudValue.self, from: data)
        try save(value)
        return value
    }

    func setDefault(_ id: UUID) throws {
        var state = try index()
        guard state.ids.contains(id) else {
            throw EditorCloudAccount.CloudError.message("This account is not saved for the selected Ada Cloud server.")
        }
        state.preferred = id
        try store(state)
    }

    func signOut(_ value: EditorCloudValue) throws {
        guard let id = value["accountId"].string.flatMap(UUID.init(uuidString:)) else {
            return
        }
        var state = try index()
        state.ids.removeAll { $0 == id }
        if state.preferred == id { state.preferred = nil }
        if try credential(in: active)?["accountId"].string.flatMap(UUID.init(uuidString:)) == id { delete(active) }
        if try credential(in: legacyKey)?["accountId"].string.flatMap(UUID.init(uuidString:)) == id { delete(legacyKey) }
        delete(key(id))
        try store(state)
    }

    private func credential(in slot: String) throws -> EditorCloudValue? {
        guard let data = try read(slot) else {
            return nil
        }
        let value = try JSONDecoder().decode(EditorCloudValue.self, from: data)
        guard value["server"].string == server else {
            return nil
        }
        return value
    }

    private func activate(_ data: Data) throws {
        try write(data, active)
        if try credential(in: legacyKey)?.object != nil { delete(legacyKey) }
    }

    private func store(_ index: Index) throws {
        try write(JSONEncoder().encode(index), indexKey)
    }
}
