import AdaAssets
@_spi(Internal) import AdaRender
import AdaUIDescription
import Foundation

actor EditorExternalAssetLibrary {
    struct Store: RawRepresentable, Hashable, Codable, Sendable {
        static let fab = Store(validated: "fab")
        static let unity = Store(validated: "unity")
        static let allCases: [Self] = [.fab, .unity]
        let rawValue: String

        init?(rawValue: String) {
            let isIdentifier = rawValue.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" }
            guard !rawValue.isEmpty, rawValue.utf8.count <= 32, isIdentifier else {
                return nil
            }
            self.rawValue = rawValue
        }

        private init(validated rawValue: String) { self.rawValue = rawValue }

        var title: String { self == .fab ? "Fab" : (self == .unity ? "Unity Asset Store" : rawValue) }
        var host: String { self == .fab ? "www.fab.com" : "assetstore.unity.com" }
        var home: URL? { URL(string: "https://" + host) }
    }

    struct Listing: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        let store: Store
        let key: String
        let url: URL
        let title: String
        var model: UUID?
        var cover: UUID?
    }

    enum Failure: LocalizedError {
        case listing, name, unavailable, file, location

        var errorDescription: String? {
            switch self {
            case .listing: "Enter a Fab or Unity Asset Store listing link."
            case .name: "Enter an asset name between 1 and 120 characters."
            case .unavailable: "This asset is no longer available in the library."
            case .file: "Choose a supported local asset file."
            case .location: "The external asset library location is unavailable."
            }
        }
    }

    private let project: URL
    private let storage: EditorStudioPluginStorage?
    private let fileManager = FileManager.default
    nonisolated let controller: EditorStudioAssetGalleryController?
    nonisolated let access: EditorStudioPluginAccess

    init(project: URL, controller: EditorStudioAssetGalleryController? = nil, pluginID: String = EditorStudioPluginManifest.assetLibraryID) {
        self.project = project.standardizedFileURL.resolvingSymlinksInPath()
        storage = try? EditorStudioPluginStorage(project: self.project, plugin: pluginID)
        self.controller = controller
        access = controller?.access ?? EditorStudioPluginAccess()
    }

    static func identity(_ raw: String) throws -> (store: Store, key: String, url: URL) {
        guard raw.utf8.count <= 2048, var url = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https", url.user == nil, url.password == nil, url.port == nil else { throw Failure.listing }
        let segments = url.path.split(separator: "/").map(String.init)
        let store: Store
        let key: String
        switch url.host?.lowercased() {
        case "fab.com", "www.fab.com":
            guard segments.count == 2, segments[0] == "listings", let id = UUID(uuidString: segments[1]) else { throw Failure.listing }
            store = .fab
            key = id.uuidString.lowercased()
            url.path = "/listings/" + key
        case "assetstore.unity.com":
            let parts = segments
            guard parts.count >= 2, let id = parts.last?.split(separator: "-").last,
                  parts.first == "packages", parts.dropFirst().allSatisfy({
                      $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
                  }),
                  !id.isEmpty, id.utf8.allSatisfy({ (48...57).contains($0) }) else { throw Failure.listing }
            store = .unity
            key = String(id)
            url.path = "/" + parts.joined(separator: "/")
        default: throw Failure.listing
        }
        url.host = store.host
        url.query = nil
        url.fragment = nil
        guard let canonical = url.url else { throw Failure.listing }
        return (store, key, canonical)
    }

    func search(_ query: String = "", store: Store? = nil) async throws -> [Listing] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let controller {
            let all = try sortedListings()
            let result = try await controller.call(controller.layout.actions.filter, searchInput(query: query, store: store?.rawValue ?? "", listings: all))
            guard let ids = result.array, ids.count <= all.count else { throw Failure.location }
            let records = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
            var seen = Set<UUID>()
            return try ids.map { value in
                guard let raw = value.string, let id = UUID(uuidString: raw), let listing = records[id], seen.insert(id).inserted else { throw Failure.location }
                return listing
            }
        }
        return try read().filter {
            (store == nil || $0.store == store) && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query))
        }.sorted { ($0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending) }
    }

    func add(title: String, link: String) async throws -> Listing {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...120).contains(title.count), title.utf8.count <= 480 else { throw Failure.name }
        let source = try await listingIdentity(link)
        var listings = try read()
        if let existing = listings.first(where: { $0.store == source.store && $0.key == source.key }) {
            return existing
        }
        guard listings.count < 2_000 else { throw Failure.location }
        let listing = Listing(id: UUID(), store: source.store, key: source.key, url: source.url, title: title)
        listings.append(listing)
        try commit { try write(listings) }
        return listing
    }

    private func listingIdentity(_ link: String) async throws -> (store: Store, key: String, url: URL) {
        guard let controller else {
            return try Self.identity(link)
        }
        let input = try EditorStudioAssetGalleryController.listingInput(link)
        let result = try await controller.call(controller.layout.actions.identify, input)
        guard case let .object(values) = result, let store = values["store"]?.string.flatMap(Store.init(rawValue:)),
              let layoutStore = controller.layout.stores.first(where: { $0.id == store.rawValue }),
              let key = values["key"]?.string, !key.isEmpty, key.utf8.count <= 128,
              let value = values["url"]?.string, value.utf8.count <= 2_048, let url = URL(string: value),
              EditorStudioAssetGalleryController.isPublicHTTPS(url), url.host == layoutStore.homepage.host,
              url.query == nil, url.fragment == nil else { throw Failure.listing }
        try Task.checkCancellation()
        return (store, key, url)
    }

    private func sortedListings() throws -> [Listing] {
        try read().sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private func searchInput(query: String, store: String, listings: [Listing], asset: String = "", includesLocalFiles: Bool = false) -> UIValue {
        let locale = Locale.current
        func folded(_ value: String) -> UIValue {
            .string(value.folding(options: .caseInsensitive, locale: locale).precomposedStringWithCanonicalMapping)
        }
        let rows: [UIValue] = listings.map { listing in
            .object([
                "asset": .string(listing.id.uuidString), "store": .string(listing.store.rawValue), "name": .string(listing.title),
                "searchTitle": folded(listing.title),
                "localFile": .bool(includesLocalFiles && modelURL(for: listing) != nil)
            ])
        }
        return .object(["query": folded(query), "store": .string(store), "rows": .array(rows), "asset": .string(asset)])
    }

    func performAI(_ action: String, input: EditorCloudValue) async throws -> EditorCloudValue {
        guard let controller else { throw Failure.unavailable }
        let query = input["query"].string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let store = input["store"].string ?? ""
        let asset = input["asset"].string ?? ""
        let listings = try sortedListings()
        let candidates = asset.isEmpty ? listings : listings.filter { $0.id.uuidString == asset }
        let snapshot = searchInput(query: query, store: store, listings: candidates, asset: asset, includesLocalFiles: true)
        let output = try await controller.callForAI(action, snapshot)
        let data = try JSONEncoder().encode(output)
        guard data.count <= 16_000 else { throw Failure.unavailable }
        return try JSONDecoder().decode(EditorCloudValue.self, from: data)
    }

    func modelURL(for listing: Listing) -> URL? {
        file(for: listing.model, suffix: "glb")
    }

    func listing(id: UUID) throws -> Listing? {
        try read().first { $0.id == id }
    }

    func coverURL(for listing: Listing) -> URL? {
        file(for: listing.cover, suffix: "cover")
    }

    func thumbnailURL(for listing: Listing) -> URL? {
        file(for: listing.model, suffix: "preview-v1.png")
    }

    func image(at url: URL) -> Image? {
        guard let data = try? EditorStudioPluginManifest.readFile(url, limit: Self.attachmentLimit(cover: true)),
              let decoded = try? Image.decodedImportByteCount(from: data), decoded <= 4_194_304 else {
                  return nil
              }
        return try? Image.decode(from: data)
    }

    func attach(_ source: URL, listing: UUID, cover: Bool) async throws {
        try await approveAttachment("attach", listing: listing, kind: cover ? "cover" : "model")
        let format = source.pathExtension.lowercased()
        guard (cover ? ["jpeg", "jpg", "png"] : ["glb"]).contains(format) else { throw Failure.file }
        let data: Data
        if cover {
            data = try EditorStudioPluginManifest.readFile(source, limit: Self.attachmentLimit(cover: true))
            guard try Image.decodedImportByteCount(from: data) <= 4_194_304 else { throw Failure.file }
            _ = try Image.decode(from: data)
        } else {
            data = try validatedModelBytes(source)
        }
        try Task.checkCancellation()
        var all = try read()
        guard let index = all.firstIndex(where: { $0.id == listing }) else { throw Failure.unavailable }
        let id = UUID()
        let suffix = cover ? "cover" : "glb"
        let previous = cover ? all[index].cover : all[index].model
        let output = try managedFile(id, suffix: suffix)
        try commit {
            try data.write(to: output, options: .withoutOverwriting)
            do {
                if cover { all[index].cover = id } else { all[index].model = id }
                try write(all)
            } catch {
                try? fileManager.removeItem(at: output)
                throw error
            }
            if let previous = file(for: previous, suffix: suffix) { try? fileManager.removeItem(at: previous) }
            if !cover, let preview = file(for: previous, suffix: "preview-v1.png") { try? fileManager.removeItem(at: preview) }
        }
    }

    func removeModel(listing: UUID) async throws {
        try await approveAttachment("remove", listing: listing)
        var all = try read()
        guard let index = all.firstIndex(where: { $0.id == listing }) else { throw Failure.unavailable }
        try Task.checkCancellation()
        guard let revision = all[index].model else {
            return
        }
        let original = file(for: revision, suffix: "glb")
        let staged = try managedFile(revision, suffix: "removing")
        try commit {
            if let original { try fileManager.moveItem(at: original, to: staged) }
            do {
                all[index].model = nil
                try write(all)
            } catch {
                if let original { try? fileManager.moveItem(at: staged, to: original) }
                throw error
            }
            if original != nil { try? fileManager.removeItem(at: staged) }
            if let preview = file(for: revision, suffix: "preview-v1.png") { try? fileManager.removeItem(at: preview) }
        }
    }

    func reconcile() throws {
        try Task.checkCancellation()
        try commit { try recoverLibraryFiles() }
    }

    private func recoverLibraryFiles() throws {
        let all = try read()
        let root = try libraryDirectory()
        guard try regularFile(root.appendingPathComponent("listings.json")) else {
            return
        }
        let models = Set(all.compactMap(\.model))
        let covers = Set(all.compactMap(\.cover))
        let files = try fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        for url in files {
            let parts = url.lastPathComponent.split(separator: ".", maxSplits: 1)
            guard parts.count == 2, let id = UUID(uuidString: String(parts[0])), try regularFile(url) else { continue }
            switch parts[1] {
            case "removing" where models.contains(id):
                let model = try managedFile(id, suffix: "glb")
                if fileManager.fileExists(atPath: model.path) { try fileManager.removeItem(at: url) } else { try fileManager.moveItem(at: url, to: model) }
            case "removing":
                try fileManager.removeItem(at: url)
            case "glb", "preview-v1.png":
                if !models.contains(id) { try fileManager.removeItem(at: url) }
            case "cover":
                if !covers.contains(id) { try fileManager.removeItem(at: url) }
            default: break
            }
        }
    }

    func cacheThumbnail(_ image: Image, listing: UUID, revision: UUID) throws {
        try Task.checkCancellation()
        let png = try image.pngData()
        guard png.count <= 1_000_000, try read().contains(where: { $0.id == listing && $0.model == revision }) else {
            return
        }
        try Task.checkCancellation()
        let url = try managedFile(revision, suffix: "preview-v1.png")
        try commit { try png.write(to: url, options: .atomic) }
    }

    func modelImport(listing: UUID, assets: URL) async throws -> URL {
        try await approveAttachment("import", listing: listing)
        guard let listing = try read().first(where: { $0.id == listing }), let model = modelURL(for: listing),
              let revision = listing.model else { throw Failure.unavailable }
        let resolved = canonicalLocation(assets.standardizedFileURL)
        guard resolved.pathComponents.starts(with: project.pathComponents), resolved.pathComponents.count > project.pathComponents.count else {
            throw Failure.location
        }
        let target = resolved.appendingPathComponent("ExternalAssets/\(listing.id.uuidString)", isDirectory: true)
        guard canonicalLocation(target).pathComponents == target.pathComponents else { throw Failure.location }
        let destination = target.appendingPathComponent("model-\(revision.uuidString).glb")
        let bytes = try validatedModelBytes(model)
        if try regularFile(destination) {
            guard try EditorStudioPluginManifest.readFile(destination, limit: bytes.count) == bytes else { throw Failure.location }
            return destination
        }
        try Task.checkCancellation()
        try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
        let temporary = target.appendingPathComponent(".\(UUID().uuidString).glb")
        defer { try? fileManager.removeItem(at: temporary) }
        try bytes.write(to: temporary, options: .withoutOverwriting)
        try Task.checkCancellation()
        try commit { try fileManager.moveItem(at: temporary, to: destination) }
        return destination
    }

    private func approveAttachment(_ action: String, listing id: UUID, kind: String = "model") async throws {
        guard let controller else {
            return
        }
        guard let listing = try listing(id: id) else { throw Failure.unavailable }
        let input: UIValue = .object(["action": .string(action), "kind": .string(kind), "localFile": .bool(modelURL(for: listing) != nil)])
        guard case let .object(result) = try await controller.call(controller.layout.actions.attachment, input),
              result["allow"]?.bool == true else { throw Failure.unavailable }
        try Task.checkCancellation()
    }

    static func attachmentLimit(cover: Bool) -> Int {
        cover ? 4_000_000 : 32 * 1024 * 1024
    }

    private func validatedModelBytes(_ url: URL) throws -> Data {
        let data = try EditorStudioPluginManifest.readFile(url, limit: Self.attachmentLimit(cover: false))
        try EditorModelAssetImporter.requireSelfContainedGLB(data)
        _ = try NativeGLTFLoader().load(data: data, allowExternalResources: false)
        return data
    }

    private func read() throws -> [Listing] {
        let url = try libraryDirectory().appendingPathComponent("listings.json")
        guard try regularFile(url) else {
            return []
        }
        let data = try EditorStudioPluginManifest.readFile(url, limit: 4_000_000)
        let listings = try JSONDecoder().decode([Listing].self, from: data)
        let fileIDs = listings.flatMap { [$0.model, $0.cover].compactMap { $0 } }
        guard listings.count <= 2_000, Set(listings.map(\.id)).count == listings.count,
              Set(fileIDs).count == fileIDs.count else { throw Failure.location }
        var keys: Set<String> = []
        for listing in listings {
            guard validIdentity(listing), (1...120).contains(listing.title.count), listing.title.utf8.count <= 480,
                  keys.insert(listing.store.rawValue + "/" + listing.key).inserted else { throw Failure.location }
        }
        return listings
    }

    private func validIdentity(_ listing: Listing) -> Bool {
        if let controller {
            return EditorStudioAssetGalleryController.isPublicHTTPS(listing.url) && listing.url.query == nil && listing.url.fragment == nil &&
                controller.layout.stores.contains { $0.id == listing.store.rawValue && $0.homepage.host == listing.url.host } &&
                !listing.key.isEmpty && listing.key.utf8.count <= 128
        }
        guard let identity = try? Self.identity(listing.url.absoluteString) else {
            return false
        }
        return identity.store == listing.store && identity.key == listing.key && identity.url == listing.url
    }

    private func write(_ listings: [Listing]) throws {
        let root = try libraryDirectory()
        if !fileManager.fileExists(atPath: root.path) {
            try fileManager.createDirectory(at: root, withIntermediateDirectories: controller != nil)
        }
        let url = root.appendingPathComponent("listings.json")
        _ = try regularFile(url)
        let data = try JSONEncoder().encode(listings)
        guard data.count <= 4_000_000 else { throw Failure.location }
        try data.write(to: url, options: .atomic)
    }

    private func commit<T: Sendable>(_ operation: () throws -> T) throws -> T {
        try access.commit(operation)
    }

    private func libraryDirectory() throws -> URL {
        guard let directory = try storage?.dataDirectory(legacyCompatible: controller == nil) else { throw Failure.location }
        guard directory.resolvingSymlinksInPath().pathComponents == directory.pathComponents else { throw Failure.location }
        return directory
    }

    private func managedFile(_ id: UUID, suffix: String) throws -> URL {
        let url = try libraryDirectory().appendingPathComponent(id.uuidString + "." + suffix)
        _ = try regularFile(url)
        return url
    }

    private func file(for id: UUID?, suffix: String) -> URL? {
        guard let id, let url = try? managedFile(id, suffix: suffix), (try? regularFile(url)) == true else {
            return nil
        }
        return url
    }

    private func regularFile(_ url: URL) throws -> Bool {
        guard url.resolvingSymlinksInPath().pathComponents == url.pathComponents else { throw Failure.location }
        guard fileManager.fileExists(atPath: url.path) else {
            return false
        }
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw Failure.location }
        return true
    }

    /// Windows does not expand short path components when the leaf does not
    /// exist yet. Resolve the existing ancestor before checking containment.
    private func canonicalLocation(_ url: URL) -> URL {
        let base = url.deletingLastPathComponent()
        if base.pathComponents.count >= url.pathComponents.count ||
            fileManager.fileExists(atPath: url.path) ||
            (try? fileManager.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return url.resolvingSymlinksInPath().standardizedFileURL
        }
        return canonicalLocation(base).appendingPathComponent(url.lastPathComponent, isDirectory: url.hasDirectoryPath)
    }
}
