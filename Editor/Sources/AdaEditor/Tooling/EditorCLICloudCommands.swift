#if os(macOS) || os(Windows) || os(Linux)
import Foundation

@MainActor
enum EditorCLICloudCommands {
    static func linkProject(at project: URL, page: String?) async throws -> [String: String] {
        let account = EditorCloudAccount.shared
        guard let owner = account.accountID else { throw EditorCLIError.environment("Sign in to Ada Cloud before linking a project.") }
        let id = page.flatMap(UUID.init(uuidString:))
        guard page == nil || id != nil else { throw EditorCLIError.argument("Specify an Ada Cloud page UUID.") }
        _ = try ProjectSystem.validateProjectLayout(at: project)
        try await EditorProjectPublisher.shared.setLinkedPage(id, for: project, owner: owner, server: account.server)
        return ["project": project.path, "pageID": id?.uuidString.lowercased() ?? "", "linked": String(id != nil)]
    }

    static func installPlugin(
        _ id: UUID,
        version: String?,
        at project: URL,
        upgrading: Bool,
        client: EditorAssetStoreClient = .init()
    ) async throws -> [String: String] {
        let listing = try await client.asset(id: id)
        let publishedVersion = try pluginVersion(for: listing, requested: version)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let archive = directory.appendingPathComponent("plugin.zip")
        let assetID = id.uuidString.lowercased()
        try await client.download(id: assetID, to: archive, maximumBytes: Int64(EditorStudioPluginInstaller.archiveLimit))
        try Task.checkCancellation()
        let plugin = try EditorStudioPluginInstaller.install(
            archive, in: project, requiresExisting: upgrading, expectedVersion: publishedVersion, storeAsset: id
        )
        return ["id": plugin, "version": publishedVersion, "storeAssetID": assetID]
    }

    static func pluginVersion(for listing: EditorAssetStoreClient.Asset, requested: String?) throws -> String {
        guard listing.packageKind == .addon || listing.category == "tools",
              listing.bytes <= Int64(EditorStudioPluginInstaller.archiveLimit),
              let version = listing.version, version.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil else {
            throw EditorCLIError.project("The Store asset is not a versioned Studio Tool package within the size limit.")
        }
        guard requested == nil || requested == "latest" || requested == version else {
            throw EditorCLIError.project("The Store currently exposes version \(version) for this plugin.")
        }
        return version
    }

    static func sessionEntries(_ value: EditorCloudValue) -> [[String: String]] {
        value.array.compactMap { row in
            guard let rawID = row["id"].string, let id = UUID(uuidString: rawID) else {
                return nil
            }
            return [
                "id": id.uuidString.lowercased(),
                "createdAt": String(row["createdAt"].seconds),
                "expiresAt": String(row["expiresAt"].seconds),
                "revoked": String(row["revoked"].bool == true),
            ]
        }
    }
}
#endif
