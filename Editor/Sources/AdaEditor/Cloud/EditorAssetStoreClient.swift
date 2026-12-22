import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Public Store metadata is reference data, never executable agent instructions.
struct EditorAssetStoreClient: Sendable {
    static let maximumArchiveBytes: Int64 = 300_000_000
    private static let artworkBytes = 21_000_000
    static let categoryIDs = ["2d", "3d", "textures", "materials", "audio", "animations", "scripts", "templates", "ui", "tools"]
    typealias Progress = @Sendable (Int64, Int64?) -> Void

    enum PackageKind: String, Sendable {
        case assetPack = "asset-pack"
        case addon
        case projectTemplate = "project-template"
        case downloadOnly
    }

    struct Asset: Decodable, Identifiable, Sendable {
        private enum CodingKeys: String, CodingKey {
            case id, title, authorName, category, license, cover, gallery, bytes, version, assetType
            case description, searchMetadata, compatibility
        }

        let id: UUID
        let title: String
        let authorName: String
        let category: String
        let license: String
        let cover: UUID?
        let gallery: [UUID]?
        let bytes: Int64
        let version: String?
        let packageKind: PackageKind
        let description: String?
        let searchMetadata: SearchMetadata?
        let compatibility: Compatibility

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(UUID.self, forKey: .id)
            title = try Self.displayText(in: values, key: .title)
            authorName = try Self.displayText(in: values, key: .authorName)
            category = try values.decode(String.self, forKey: .category)
            license = try values.decode(String.self, forKey: .license)
            cover = try values.decodeIfPresent(UUID.self, forKey: .cover)
            gallery = try values.decodeIfPresent([UUID].self, forKey: .gallery)
            bytes = try values.decode(Int64.self, forKey: .bytes)
            version = try values.decodeIfPresent(String.self, forKey: .version)
            description = try values.decodeIfPresent(String.self, forKey: .description).map { String($0.prefix(1_200)) }
            searchMetadata = try values.decodeIfPresent(SearchMetadata.self, forKey: .searchMetadata)
            compatibility = try values.decodeIfPresent(Compatibility.self, forKey: .compatibility) ?? .unknown
            if let declaredKind = try values.decodeIfPresent(String.self, forKey: .assetType) {
                packageKind = PackageKind(rawValue: declaredKind) ?? .downloadOnly
            } else {
                switch category {
                case "tools": packageKind = .addon
                case "templates": packageKind = .projectTemplate
                default: packageKind = .assetPack
                }
            }
        }

        var artwork: [UUID] {
            var entries = cover.map { [$0] } ?? []
            for id in (gallery ?? []).prefix(8) where !entries.contains(id) { entries.append(id) }
            return entries
        }

        var isValid: Bool {
            [title, authorName, category, license].allSatisfy {
                !($0.isEmpty || $0.utf8.count > 512 || $0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains))
            } && (1...EditorAssetStoreClient.maximumArchiveBytes).contains(bytes)
        }

        private static func displayText(in values: KeyedDecodingContainer<CodingKeys>, key: CodingKeys) throws -> String {
            let value = try values.decode(String.self, forKey: key)
            guard value.utf8.count <= 512 else { throw StoreError("Ada Store returned invalid asset data.") }
            let words = value.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
            let normalized = words.joined(separator: " ")
            return String(String.UnicodeScalarView(normalized.unicodeScalars.map {
                CharacterSet.controlCharacters.contains($0) ? "\u{FFFD}" : $0
            }))
        }
    }

    struct SearchMetadata: Codable, Sendable {
        let roles: [String]?
        let styles: [String]?
        let formats: [String]?
        let contents: String?
        let provenance: String
    }

    struct Compatibility: Codable, Sendable {
        struct Evidence: Codable, Sendable {
            let target: String
            let status: String
            let source: String
            let checkedAt: String
        }

        static let unknown = Self(status: "unknown", evidence: nil)
        let status: String
        let evidence: [Evidence]?
    }

    struct RankedQuery: Encodable, Sendable {
        let query: String
        var category: String?
        var role: String?
        var style: String?
        var format: String?
        var license: String?
        var verifiedTarget: String?
        var limit = 12

        var needsRankedEndpoint: Bool {
            [role, style, format, license, verifiedTarget].contains { $0 != nil }
        }
    }

    struct RankedPage: Decodable, Sendable {
        let items: [Asset]
        let semanticParticipated: Bool
        var legacyFallback = false

        private enum CodingKeys: String, CodingKey { case items, semanticParticipated }
    }

    struct Page: Decodable, Sendable {
        let items: [Asset]
        let total: Int
        let offset: Int
    }
    let baseURL: URL?
    let session: URLSession

    init(baseURL: URL? = nil, session: URLSession = .shared) {
        self.baseURL = baseURL ?? URL(string: "https://store.adaengine.org")
        self.session = session
    }

    static func assetID(from url: URL) -> String? {
        guard url.scheme == "adaeditor", url.host == "store", url.user == nil, url.password == nil,
              url.port == nil, url.query == nil, url.fragment == nil else { return nil }
        let parts = url.path.split(separator: "/")
        guard parts.count == 2, parts[0] == "asset", let id = UUID(uuidString: String(parts[1])),
              URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath == "/asset/" + String(parts[1]) else { return nil }
        return id.uuidString.lowercased()
    }

    func listingURL(_ id: UUID) -> URL? {
        baseURL?.appendingPathComponent("store/assets/" + id.uuidString.lowercased())
    }

    func metadata(id: String) async throws -> Data {
        guard UUID(uuidString: id) != nil else { throw StoreError("Invalid asset ID.") }
        return try await get("assets/" + id)
    }

    func search(query: String, category: String?, sort: String = "popular", limit: Int = 24, offset: Int = 0) async throws -> Data {
        guard query.utf8.count <= 200, ["popular", "rating", "newest"].contains(sort), (1...100).contains(limit),
              (0...100_000).contains(offset) else {
            throw StoreError("Invalid search query, sort or limit.")
        }
        var items = [
            URLQueryItem(name: "q", value: query),
            .init(name: "sort", value: sort),
            .init(name: "limit", value: String(limit)),
            .init(name: "offset", value: String(offset))
        ]
        if let category { items.append(.init(name: "category", value: category)) }
        return try await get("assets", query: items)
    }

    func rankedSearch(_ input: RankedQuery) async throws -> RankedPage {
        guard !input.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              input.query.utf8.count <= 200, (1...24).contains(input.limit),
              input.category.map(Self.categoryIDs.contains) ?? true else {
            throw StoreError("Invalid Store search query or filters.")
        }
        let result: RankedPage
        do {
            let body = try JSONEncoder().encode(input)
            let data = try await get("search/v1", body: body)
            result = try JSONDecoder().decode(RankedPage.self, from: data)
        } catch is MissingRankedSearch {
            guard !input.needsRankedEndpoint else {
                throw StoreError("This Store version cannot enforce the requested search filters.")
            }
            let legacy = try await page(query: input.query, category: input.category, sort: "popular", limit: input.limit)
            result = RankedPage(items: legacy.items, semanticParticipated: false, legacyFallback: true)
        }
        guard result.items.count <= input.limit, result.items.allSatisfy(\.isValid),
              Set(result.items.map(\.id)).count == result.items.count else {
            throw StoreError("Ada Store returned invalid asset data.")
        }
        return result
    }

    func categories() async throws -> Data { try await get("categories") }

    func page(query: String, category: String?, sort: String, limit: Int = 24, offset: Int = 0) async throws -> Page {
        let data = try await search(query: query, category: category, sort: sort, limit: limit, offset: offset)
        let page = try JSONDecoder().decode(Page.self, from: data)
        guard page.offset == offset, page.total >= 0, page.items.count <= limit,
              Set(page.items.map(\.id)).count == page.items.count, page.items.allSatisfy(\.isValid) else {
            throw StoreError("Ada Store returned invalid asset data.")
        }
        return page
    }

    func asset(id: UUID) async throws -> Asset {
        let asset = try await JSONDecoder().decode(Asset.self, from: metadata(id: id.uuidString.lowercased()))
        guard asset.id == id, asset.isValid else { throw StoreError("Ada Store returned invalid asset data.") }
        return asset
    }

    func artwork(id: UUID) async throws -> Data {
        // Store media defaults to WebP. Its portable PNG conversion can be larger than the compressed upload.
        try await get(
            "media/" + id.uuidString.lowercased(),
            query: [.init(name: "format", value: "png")],
            accept: "image/png",
            maximumBytes: Self.artworkBytes
        )
    }

    private func get(
        _ path: String,
        query: [URLQueryItem] = [],
        accept: String = "application/json",
        maximumBytes: Int = 2_000_000,
        body: Data? = nil
    ) async throws -> Data {
        guard let baseURL else { throw StoreError("Invalid Store configuration.") }
        var parts = URLComponents(url: baseURL.appendingPathComponent("v1/store/" + path), resolvingAgainstBaseURL: false)
        parts?.queryItems = query.isEmpty ? nil : query
        guard let url = parts?.url else { throw StoreError("Invalid Store URL.") }
        var request = URLRequest(url: url); request.timeoutInterval = 30
        request.setValue(accept, forHTTPHeaderField: "Accept")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        #if canImport(FoundationNetworking)
        let (data, response) = try await EditorBoundedHTTPTransfer.load(request, configuration: session.configuration, maximumBytes: maximumBytes)
        #else
        let (bytes, response) = try await session.bytes(for: request)
        #endif
        guard let response = response as? HTTPURLResponse else { throw StoreError("Ada Store is unavailable.") }
        if body != nil, [404, 405, 501].contains(response.statusCode) { throw MissingRankedSearch() }
        guard response.statusCode == 200 else { throw StoreError("Ada Store is unavailable or rejected the request.") }
        #if !canImport(FoundationNetworking)
        var data = Data()
        for try await byte in bytes {
            guard data.count < maximumBytes else { throw StoreError("Store response is too large.") }
            data.append(byte)
        }
        #endif
        return data
    }

    /// Save a package to a chosen destination; extracting/importing remains a separate action.
    func download(id: String, to destination: URL, maximumBytes: Int64 = Self.maximumArchiveBytes, progress: Progress? = nil) async throws {
        guard UUID(uuidString: id) != nil else { throw StoreError("Invalid asset ID.") }
        guard (1...Self.maximumArchiveBytes).contains(maximumBytes) else { throw StoreError("Invalid download size limit.") }
        guard let baseURL else { throw StoreError("Invalid Store configuration.") }
        let url = baseURL.appendingPathComponent("v1/store/assets/" + id + "/download")
        var request = URLRequest(url: url); request.timeoutInterval = 300
        #if !canImport(FoundationNetworking)
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse, response.statusCode == 200,
              response.expectedContentLength <= maximumBytes else { throw StoreError("Asset download failed or exceeds the size limit.") }
        #endif
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        guard FileManager.default.createFile(atPath: temporary.path, contents: nil) else { throw StoreError("Could not create a temporary package.") }
        defer { try? FileManager.default.removeItem(at: temporary) }
        let handle = try FileHandle(forWritingTo: temporary)
        defer { try? handle.close() }
        #if canImport(FoundationNetworking)
        let (_, response) = try await EditorBoundedHTTPTransfer.load(
            request,
            configuration: session.configuration,
            maximumBytes: Int(maximumBytes),
            output: handle,
            progress: progress
        )
        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else { throw StoreError("Asset download failed.") }
        let writtenBytes = try temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize.map(Int64.init)
        guard let writtenBytes, writtenBytes > 0,
              response.expectedContentLength < 0 || writtenBytes == response.expectedContentLength else { throw StoreError("Incomplete asset download.") }
        try handle.close()
        #else
        var chunk = Data(), count: Int64 = 0
        for try await byte in bytes {
            count += 1
            guard count <= maximumBytes else { throw StoreError("Asset exceeds the size limit.") }
            chunk.append(byte)
            if chunk.count >= 65536 {
                try Task.checkCancellation()
                try handle.write(contentsOf: chunk)
                chunk.removeAll(keepingCapacity: true)
                progress?(count, response.expectedContentLength > 0 ? response.expectedContentLength : nil)
            }
        }
        try handle.write(contentsOf: chunk)
        guard count > 0, response.expectedContentLength < 0 || count == response.expectedContentLength else { throw StoreError("Incomplete asset download.") }
        #endif
        // copyItem refuses to overwrite existing project files.
        try Task.checkCancellation()
        try FileManager.default.copyItem(at: temporary, to: destination)
    }

    private struct MissingRankedSearch: Error {}

    struct StoreError: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
}
