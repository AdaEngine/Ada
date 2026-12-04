import Foundation

actor EditorStudioExtensionStore {
    #if os(Windows)
    static let shared = EditorStudioExtensionStore(
        root: (EditorHostTools.environmentValue("LOCALAPPDATA").map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser)
            .appendingPathComponent("AdaStudio/Extensions", isDirectory: true).resolvingSymlinksInPath().standardizedFileURL,
        studioVersion: EditorCLIResources.studioReleaseVersion() ?? "0.0.0"
    )
    #endif

    struct InventoryItem: Equatable, Identifiable, Sendable {
        let manifest: EditorStudioExtensionManifest
        let release: String

        var id: String { manifest.extensionID }
        var grant: String { manifest.publisherFingerprint + ":" + release }
    }

    struct Candidate: Sendable {
        let manifest: EditorStudioExtensionManifest
        let contents: [String: Data]

        init(archive: URL, studioVersion: String) throws {
            contents = try EditorStudioExtensionManifest.open(archive)
            manifest = try EditorStudioExtensionManifest.inspect(contents, studioVersion: studioVersion)
        }
    }

    private struct Receipt: Codable {
        let publisherKey: Data
        let release: String
    }

    let root: URL
    private let studioVersion: String
    private let files = FileManager.default
    private var workers: [URL: Int] = [:]

    init(root: URL, studioVersion: String) {
        self.root = EditorAnimationAuthoringService.canonicalDestination(root)
        self.studioVersion = studioVersion
    }

    func inspect(_ archive: URL) throws -> Candidate {
        try Candidate(archive: archive, studioVersion: studioVersion)
    }

    @discardableResult
    func install(_ candidate: Candidate) throws -> InventoryItem {
        let manifest = candidate.manifest
        let directory = try extensionDirectory(manifest.extensionID)
        let receiptURL = directory.appendingPathComponent("active.json")
        if files.fileExists(atPath: receiptURL.path) {
            let current = try receipt(at: receiptURL)
            guard current.publisherKey == manifest.publisherKey else { throw EditorStudioExtensionError.publisherChanged }
        }
        guard let manifestData = candidate.contents["manifest.json"] else { throw EditorStudioExtensionError.invalidPackage }
        let release = EditorStudioExtensionManifest.digest(manifestData)
        let destination = directory.appendingPathComponent(release, isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        if files.fileExists(atPath: destination.path) {
            _ = try verifiedManifest(at: destination, publisher: manifest.publisherKey)
        } else {
            let stage = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try files.createDirectory(at: stage, withIntermediateDirectories: false)
            defer { try? files.removeItem(at: stage) }
            for (name, data) in candidate.contents {
                try data.write(to: stage.appendingPathComponent(name), options: .withoutOverwriting)
            }
            try files.moveItem(at: stage, to: destination)
        }
        let receipt = Receipt(publisherKey: manifest.publisherKey, release: release)
        try JSONEncoder().encode(receipt).write(to: receiptURL, options: .atomic)
        pruneReleases(in: directory, retaining: release)
        return .init(manifest: manifest, release: release)
    }

    func inventory() -> [InventoryItem] {
        guard let urls = try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else {
            return []
        }
        return urls.compactMap { try? current($0.lastPathComponent) }.sorted { $0.id < $1.id }
    }

    func uninstall(_ item: InventoryItem) throws {
        let directory = try extensionDirectory(item.id)
        guard try isActive(item) else { throw EditorStudioExtensionError.unavailable }
        try files.removeItem(at: directory.appendingPathComponent("active.json"))
        pruneReleases(in: directory, retaining: nil)
    }

    func isActive(_ item: InventoryItem) throws -> Bool {
        let directory = try extensionDirectory(item.id)
        let url = directory.appendingPathComponent("active.json")
        guard files.fileExists(atPath: url.path) else {
            return false
        }
        let receipt = try receipt(at: url)
        return receipt.release == item.release && receipt.publisherKey == item.manifest.publisherKey
    }

    func withWorker<Result: Sendable>(
        for item: InventoryItem, _ run: @Sendable (URL) async throws -> Result
    ) async throws -> Result {
        guard try isActive(item) else { throw EditorStudioExtensionError.unavailable }
        let package = try extensionDirectory(item.id)
        let directory = package.appendingPathComponent(item.release, isDirectory: true)
        let manifest = try verifiedManifest(at: directory, publisher: item.manifest.publisherKey)
        guard manifest == item.manifest else { throw EditorStudioExtensionError.invalidPackage }
        workers[directory, default: 0] += 1
        defer {
            if let count = workers[directory], count > 1 { workers[directory] = count - 1 } else { workers.removeValue(forKey: directory) }
            let pointer = package.appendingPathComponent("active.json")
            if !files.fileExists(atPath: pointer.path) {
                pruneReleases(in: package, retaining: nil)
            } else if let active = try? receipt(at: pointer) {
                pruneReleases(in: package, retaining: active.release)
            }
        }
        return try await run(directory.appendingPathComponent(manifest.worker))
    }

    private func pruneReleases(in package: URL, retaining release: String?) {
        guard let entries = try? files.contentsOfDirectory(at: package, includingPropertiesForKeys: [.isDirectoryKey]) else {
            return
        }
        for entry in entries where entry.lastPathComponent != release && entry.lastPathComponent.wholeMatch(of: /[0-9a-f]{64}/) != nil {
            let directory = package.appendingPathComponent(entry.lastPathComponent, isDirectory: true)
            guard workers[directory] == nil, EditorAnimationAuthoringService.canonicalDestination(directory).path == directory.path else { continue }
            try? files.removeItem(at: directory)
        }
    }

    private func current(_ id: String) throws -> InventoryItem {
        let directory = try extensionDirectory(id)
        let receipt = try receipt(at: directory.appendingPathComponent("active.json"))
        let manifest = try verifiedManifest(at: directory.appendingPathComponent(receipt.release, isDirectory: true), publisher: receipt.publisherKey)
        guard manifest.extensionID == id else { throw EditorStudioExtensionError.invalidPackage }
        return .init(manifest: manifest, release: receipt.release)
    }

    private func receipt(at path: URL) throws -> Receipt {
        let data = try EditorStudioExtensionManifest.read(path, limit: 4096)
        let value = try JSONDecoder().decode(Receipt.self, from: data)
        guard value.publisherKey.count == 32, value.release.wholeMatch(of: /[0-9a-f]{64}/) != nil else {
            throw EditorStudioExtensionError.invalidPackage
        }
        return value
    }

    private func verifiedManifest(at directory: URL, publisher: Data) throws -> EditorStudioExtensionManifest {
        guard EditorAnimationAuthoringService.canonicalDestination(directory).path == directory.standardizedFileURL.path else {
            throw EditorStudioExtensionError.invalidPackage
        }
        let urls = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])
        guard urls.count <= EditorStudioExtensionManifest.maximumFiles else { throw EditorStudioExtensionError.invalidPackage }
        var contents: [String: Data] = [:]
        var remaining = EditorStudioExtensionManifest.maximumBytes
        for url in urls {
            let data = try EditorStudioExtensionManifest.read(url, limit: remaining)
            contents[url.lastPathComponent] = data
            remaining -= data.count
        }
        guard let manifest = contents["manifest.json"], EditorStudioExtensionManifest.digest(manifest) == directory.lastPathComponent else {
            throw EditorStudioExtensionError.invalidPackage
        }
        return try EditorStudioExtensionManifest.verify(contents, keys: [publisher], studioVersion: studioVersion)
    }

    private func extensionDirectory(_ id: String) throws -> URL {
        guard EditorStudioExtensionManifest.validID(id) else { throw EditorStudioExtensionError.invalidPackage }
        let directory = root.appendingPathComponent(id, isDirectory: true)
        // The data root is resolved at construction. An extension directory cannot redirect writes elsewhere.
        guard EditorAnimationAuthoringService.canonicalDestination(directory).path == directory.standardizedFileURL.path else {
            throw EditorStudioExtensionError.invalidPackage
        }
        return directory
    }
}
