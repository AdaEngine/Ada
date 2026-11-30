import AdaAssets
@_spi(Internal) import AdaRender
import AdaUIDescription
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

actor EditorStudioPluginLibrary {
    struct Store: RawRepresentable, Hashable, Codable, Sendable {
        let rawValue: String

        init?(rawValue: String) {
            let isIdentifier = rawValue.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" }
            guard !rawValue.isEmpty, rawValue.utf8.count <= 32, isIdentifier else {
                return nil
            }
            self.rawValue = rawValue
        }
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
        case choose([String])

        var errorDescription: String? {
            switch self {
            case .listing: "The Studio plugin action is unavailable."
            case .name: "Enter an asset name between 1 and 120 characters."
            case .unavailable: "This asset is no longer available in the library."
            case .file: "Choose a supported local asset file."
            case .location: "The external asset library location is unavailable."
            case .choose: "Choose which model to import from the download."
            }
        }
    }

    private let project: URL
    private let storage: EditorStudioPluginStorage?
    private let fileManager = FileManager.default
    nonisolated let controller: EditorStudioPluginWorkbenchController
    nonisolated let access: EditorStudioPluginAccess

    init(project: URL, controller: EditorStudioPluginWorkbenchController, pluginID: String) {
        self.project = project.standardizedFileURL.resolvingSymlinksInPath()
        storage = try? EditorStudioPluginStorage(project: self.project, plugin: pluginID)
        self.controller = controller
        access = controller.access
    }

    /// A network queue for one workbench session. Closing the session stops its transfers.
    nonisolated func makeNetworkQueue(openBrowser: @escaping @MainActor @Sendable (URL) -> Bool) -> EditorStudioPluginNetworkQueue? {
        guard let policy = controller.networkPolicy, let storage else {
            return nil
        }
        let service = EditorStudioNetworkService(storage: storage, access: access, policy: policy)
        let credentials = policy.authentication.map { provider in
            EditorStudioPluginCredentials(plugin: controller.pluginID, provider: provider) { request in
                guard let url = request.url else { throw EditorStudioNetworkService.Failure.invalidRequest }
                try policy.authorize(url, method: .post, operation: .json)
                let configuration = URLSessionConfiguration.ephemeral
                configuration.httpCookieStorage = nil
                configuration.urlCache = nil
                let (data, response) = try await EditorBoundedHTTPTransfer.load(
                    request, configuration: configuration, maximumBytes: 65_536, followRedirects: false
                )
                guard let http = response as? HTTPURLResponse else { throw EditorStudioNetworkService.Failure.invalidResponse }
                return (data, http)
            }
        }
        return EditorStudioPluginNetworkQueue(service: service, credentials: credentials, openBrowser: openBrowser)
    }

    /// Stores a validated GLB from a downloaded file or archive as a saved listing's model.
    func attachDownload(_ file: URL, title: String, link: String, model: String?, cover: Data?) async throws -> Listing {
        let bytes = try EditorStudioPluginManifest.readFile(file, limit: 128 * 1_024 * 1_024)
        let glb: Data
        if EditorStudioPluginArchive.isArchive(bytes) {
            let archive = try EditorStudioPluginArchive(bytes)
            let models = archive.models
            let chosen = model.flatMap { name in models.first { $0.path == name } } ?? (models.count == 1 ? models.first : nil)
            guard let chosen else {
                if models.isEmpty { throw EditorStudioPluginArchive.Failure.model }
                throw Failure.choose(models.map(\.path))
            }
            glb = try archive.model(chosen, limit: Self.attachmentLimit(cover: false))
        } else {
            glb = bytes
        }
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent("ada-plugin-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        let staged = staging.appendingPathComponent("model.glb")
        try glb.write(to: staged, options: .withoutOverwriting)
        _ = try validatedModelBytes(staged)
        let listing = try await add(title: title, link: link)
        try await attach(staged, listing: listing.id, cover: false)
        if let cover, listing.cover == nil {
            let image = staging.appendingPathComponent("cover.png")
            try cover.write(to: image, options: .withoutOverwriting)
            try? await attach(image, listing: listing.id, cover: true)
        }
        return try self.listing(id: listing.id) ?? listing
    }

    func search(_ query: String = "", store: Store? = nil) async throws -> [Listing] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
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
        let input = try EditorStudioPluginWorkbenchController.listingInput(link)
        let result = try await controller.call(controller.layout.actions.identify, input)
        guard case let .object(values) = result, let store = values["store"]?.string.flatMap(Store.init(rawValue:)),
              let layoutStore = controller.layout.stores.first(where: { $0.id == store.rawValue }),
              let key = values["key"]?.string, !key.isEmpty, key.utf8.count <= 128,
              let value = values["url"]?.string, value.utf8.count <= 2_048, let url = URL(string: value),
              EditorStudioPluginWorkbenchController.isPublicHTTPS(url), url.host == layoutStore.homepage.host,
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
        let query = input["query"].string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let store = input["store"].string ?? ""
        let asset = input["asset"].string ?? ""
        let listings = try sortedListings()
        let candidates = asset.isEmpty ? listings : listings.filter { $0.id.uuidString == asset }
        let snapshot = searchInput(query: query, store: store, listings: candidates, asset: asset, includesLocalFiles: true)
        guard case var .object(arguments) = try JSONDecoder().decode(UIValue.self, from: JSONEncoder().encode(input)),
              case let .object(context) = snapshot else { throw Failure.unavailable }
        arguments.merge(context) { _, trusted in trusted }
        let output = try await controller.callForAI(action, .object(arguments))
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
        EditorStudioPluginWorkbenchController.isPublicHTTPS(listing.url) && listing.url.query == nil && listing.url.fragment == nil &&
            controller.layout.stores.contains { $0.id == listing.store.rawValue && $0.homepage.host == listing.url.host } &&
            !listing.key.isEmpty && listing.key.utf8.count <= 128
    }

    private func write(_ listings: [Listing]) throws {
        let root = try libraryDirectory()
        if !fileManager.fileExists(atPath: root.path) {
            try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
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
        guard let directory = try storage?.dataDirectory() else { throw Failure.location }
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
