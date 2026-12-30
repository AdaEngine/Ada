import AdaStudioCore

/// A native chat picker can use the public catalog on every host that supports project file access.
import Foundation

struct EditorAgentWorkflowAssets: Sendable {
    let client: EditorAssetStoreClient

    init(client: EditorAssetStoreClient = .init()) {
        self.client = client
    }

    func search(_ query: String, previous: [EditorAgentWorkflowRecord.Asset] = []) async throws -> [EditorAgentWorkflowRecord.Asset] {
        let response = try await client.rankedSearch(.init(query: query, limit: 8))
        let choices = Dictionary(uniqueKeysWithValues: previous.map { ($0.id, $0) })
        var matches: [EditorAgentWorkflowRecord.Asset] = response.items.filter { $0.packageKind == .assetPack }.prefix(4).map { asset in
            .init(
                id: asset.id,
                title: asset.title,
                author: asset.authorName,
                license: asset.license,
                listing: client.listingURL(asset.id),
                artworkID: asset.artwork.first,
                bytes: asset.bytes,
                version: asset.version,
                selected: choices[asset.id]?.selected ?? false,
                note: choices[asset.id]?.note ?? ""
            )
        }
        let returned = Set(matches.map(\.id))
        matches.append(contentsOf: previous.filter { ($0.selected || !$0.note.isEmpty) && !returned.contains($0.id) }.prefix(12))
        return Array(matches.prefix(16))
    }

    /// The caller confirms the selection first. Nothing under Assets is changed before all files are verified.
    func stage(
        _ record: EditorAgentWorkflowRecord,
        onDownload: @escaping @Sendable (String, Int64, Int64?) -> Void
    ) async throws -> Staging {
        let ids = Set(record.selectedAssetIDs)
        guard record.canImportSelection, (1...12).contains(ids.count) else { throw Failure.invalidSelection }
        let fileManager = FileManager.default
        let root = URL(fileURLWithPath: record.projectPath, isDirectory: true)
        let assetRoot = try Self.checkedAssetRoot(in: root)
        let staging = root.appendingPathComponent(".ada-chat-import-" + UUID().uuidString, isDirectory: true)
        let payload = staging.appendingPathComponent("payload", isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: false)
        do {
            try fileManager.createDirectory(at: payload, withIntermediateDirectories: false)
            var remainingBytes = StudioSnapshot.maximumBytes
            var remainingFiles = StudioSnapshot.maximumFiles
            var paths: [String] = []
            for id in ids.sorted(by: { $0.uuidString < $1.uuidString }) {
                try Task.checkCancellation()
                let listing = try await client.asset(id: id)
                let choices = record.assetGroups.filter { !$0.skipped }.flatMap { $0.assets ?? [] }
                    .filter { $0.id == id && $0.selected }
                guard !choices.isEmpty, choices.allSatisfy({ $0.matches(listing) }) else { throw Failure.listingChanged }
                let folder = id.uuidString.lowercased()
                let archive = staging.appendingPathComponent(folder + ".zip")
                guard listing.bytes <= Int64(StudioSnapshot.maximumBytes) else { throw Failure.invalidArchive }
                onDownload(listing.title, 0, listing.bytes)
                try await client.download(id: folder, to: archive, maximumBytes: Int64(StudioSnapshot.maximumBytes)) { count, total in
                    onDownload(listing.title, count, total ?? listing.bytes)
                }
                let entries = try Self.readPack(at: archive, bytes: remainingBytes, files: remainingFiles)
                remainingBytes -= entries.reduce(0) { $0 + $1.data.count }
                remainingFiles -= entries.count
                try fileManager.removeItem(at: archive)
                for entry in entries {
                    try Task.checkCancellation()
                    let path = folder + "/" + entry.path
                    let destination = payload.appendingPathComponent(path)
                    try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try entry.data.write(to: destination, options: .withoutOverwriting)
                    paths.append(path)
                }
            }
            return Staging(root: staging, payload: payload, assetRoot: assetRoot, paths: paths)
        } catch {
            try? fileManager.removeItem(at: staging)
            throw error
        }
    }

    private static func checkedAssetRoot(in root: URL) throws -> URL {
        let project = try ProjectSystem.loadProject(at: root)
        let assetRoot = root.appendingPathComponent(project.paths.assets ?? "Assets", isDirectory: true).standardizedFileURL
        guard assetRoot != root, assetRoot.pathComponents.starts(with: root.pathComponents),
            assetRoot.resolvingSymlinksInPath().path == assetRoot.path
        else { throw Failure.invalidProject }
        return assetRoot
    }

    /// Move only the unchanged chat-owned import out of the visible project, preserving its files.
    static func undo(_ record: EditorAgentWorkflowRecord, in project: URL) throws {
        guard record.matchesSavedProject(project), let folder = record.importedFolder, folder.hasPrefix("AdaStore-"),
            UUID(uuidString: String(folder.dropFirst("AdaStore-".count))) != nil
        else { throw Failure.invalidProject }
        let root = project.resolvingSymlinksInPath().standardizedFileURL
        let current = try checkedAssetRoot(in: root).appendingPathComponent(folder, isDirectory: true)
        guard current.resolvingSymlinksInPath().path == current.path,
            try current.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]).isDirectory == true
        else { throw Failure.invalidProject }
        let recovered = root.appendingPathComponent(".ada-chat-undo-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.moveItem(at: current, to: recovered)
    }

    struct Staging: Sendable {
        let root: URL
        let payload: URL
        let assetRoot: URL
        let paths: [String]

        func discard() {
            try? FileManager.default.removeItem(at: root)
        }

        /// One same-volume rename commits all selected packs.
        func commit() throws -> (folder: String, paths: [String]) {
            try Task.checkCancellation()
            let fileManager = FileManager.default
            guard assetRoot.resolvingSymlinksInPath().path == assetRoot.path else { throw Failure.invalidProject }
            try fileManager.createDirectory(at: assetRoot, withIntermediateDirectories: true)
            let folder = "AdaStore-" + UUID().uuidString.lowercased()
            try fileManager.moveItem(at: payload, to: assetRoot.appendingPathComponent(folder, isDirectory: true))
            let project = root.deletingLastPathComponent()
            let relative = String(assetRoot.path.dropFirst(project.path.count + 1))
            return (folder, paths.map { relative + "/" + folder + "/" + $0 })
        }
    }

    private struct Manifest: Decodable {
        let format: Int
        let assets: [String]
        let dependencies: [String]
    }

    enum Failure: LocalizedError {
        case invalidSelection
        case listingChanged
        case invalidProject
        case invalidArchive

        var errorDescription: String? {
            switch self {
            case .invalidSelection: return "Choose verified asset packs from Ada Asset Store."
            case .listingChanged: return "The Store listing changed. Search again and review the selection."
            case .invalidProject: return "The project asset directory is unavailable."
            case .invalidArchive: return "The asset pack has invalid files or dependencies."
            }
        }
    }

    static func readPack(at archive: URL, bytes: Int, files: Int) throws -> [StudioFile] {
        guard bytes > 0, files > 0 else { throw Failure.invalidArchive }
        let manifestPath = "ada-manifest.json"
        let entries = try StudioArchive.decode(
            Data(contentsOf: archive),
            maximumBytes: bytes,
            maximumFileBytes: min(bytes, 16 * 1024 * 1024),
            maximumFiles: files,
            regularFilesOnly: true,
            allowDirectoryEntries: true,
            permits: Self.safeArchivePath
        )
        let payload: [StudioFile]
        if let entry = entries.first(where: { $0.path == manifestPath }) {
            let manifest = try JSONDecoder().decode(Manifest.self, from: entry.data)
            let names = manifest.assets + manifest.dependencies
            let files = entries.filter { $0.path != manifestPath }
            guard manifest.format == 1, !manifest.assets.isEmpty, Set(names).count == names.count,
                Set(names.map { $0.lowercased() }).count == names.count,
                files.allSatisfy({ $0.path.hasPrefix("Assets/") && StudioSnapshot.validPath($0.path) })
            else { throw Failure.invalidArchive }
            payload = files.map { StudioFile(path: String($0.path.dropFirst(7)), data: $0.data) }
            guard Set(names) == Set(payload.map(\.path)) else { throw Failure.invalidArchive }
        } else {
            // Public Store ZIPs can ship media and README/license files without a Studio manifest.
            payload = entries.filter { file in
                let ext = URL(fileURLWithPath: file.path).pathExtension.lowercased()
                return Self.storeFileExtensions.contains(ext)
            }
        }
        guard !payload.isEmpty else { throw Failure.invalidArchive }
        let paths = Set(payload.map(\.path))
        for file in payload where URL(fileURLWithPath: file.path).pathExtension.lowercased() == "gltf" {
            try verifyModelDependencies(file, paths: paths)
        }
        return payload
    }

    private static let storeFileExtensions: Set<String> = [
        "png", "jpg", "jpeg", "webp", "tga", "wav", "ogg", "mp3", "ttf", "otf", "glb", "gltf", "bin", "vox", "txt", "md",
    ]

    private static let reservedFileNames = Set(
        ["CON", "PRN", "AUX", "NUL"] + ["COM", "LPT"].flatMap { prefix in "123456789¹²³".map { prefix + String($0) } }
    )

    private static func safeArchivePath(_ path: String) -> Bool {
        let forbidden = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "\\:<>|*?\""))
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        return path.utf8.count <= 512 && path.rangeOfCharacter(from: forbidden) == nil
            && components.allSatisfy { part in
                !part.isEmpty && !part.hasPrefix(".") && !part.hasSuffix(".")
                    && !part.hasSuffix(" ") && !Self.reservedFileNames.contains(part.split(separator: ".").first?.uppercased() ?? "")
            }
    }

    private static func verifyModelDependencies(_ file: StudioFile, paths: Set<String>) throws {
        guard let model = try JSONSerialization.jsonObject(with: file.data) as? [String: Any] else { throw Failure.invalidArchive }
        let folder = file.path.split(separator: "/").dropLast().map(String.init)
        let resources = (model["buffers"] as? [[String: Any]] ?? []) + (model["images"] as? [[String: Any]] ?? [])
        for resource in resources {
            guard let uri = resource["uri"] as? String, !uri.hasPrefix("data:") else {
                continue
            }
            guard let name = uri.removingPercentEncoding,
                let first = name.split(separator: "/").first, !first.contains(":"),
                safeArchivePath(name),
                paths.contains((folder + [name]).joined(separator: "/"))
            else { throw Failure.invalidArchive }
        }
    }
}
