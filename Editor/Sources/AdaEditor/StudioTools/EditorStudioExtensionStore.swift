import AdaScriptCompilerCore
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
    #elseif os(Linux)
    static let shared = EditorStudioExtensionStore(
        root: (EditorHostTools.environmentValue("XDG_DATA_HOME").flatMap { path in
            path.hasPrefix("/") ? URL(fileURLWithPath: path, isDirectory: true) : nil
        } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/share", isDirectory: true))
            .appendingPathComponent("AdaStudio/Extensions", isDirectory: true),
        studioVersion: EditorCLIResources.studioReleaseVersion() ?? "0.0.0"
    )
    #endif

    struct InventoryItem: Equatable, Identifiable, Sendable {
        let manifest: EditorStudioExtensionManifest
        let schema: AdaScriptToolSchema
        let release: String

        var id: String { manifest.extensionID }
        var grant: String { manifest.publisherFingerprint + ":" + release }
    }

    struct Candidate: Sendable {
        let verified: EditorStudioExtensionManifest.Verified
        let contents: [String: Data]
        var manifest: EditorStudioExtensionManifest { verified.manifest }

        init(archive: URL, studioVersion: String, host: EditorStudioExtensionPlatform, speechPublishers: Set<Data>) throws {
            contents = try EditorStudioExtensionManifest.open(archive)
            verified = try EditorStudioExtensionManifest.inspect(contents, studioVersion: studioVersion, host: host, speechPublishers: speechPublishers)
        }
    }

    private struct Receipt: Codable {
        let publisherKey: Data
        let release: String
    }

    let root: URL
    private let studioVersion: String
    private let speechPublishers: Set<Data>
    private let hostPlatform: EditorStudioExtensionPlatform?
    private let files = FileManager.default
    private var workers: [URL: Int] = [:]

    init(
        root: URL,
        studioVersion: String,
        hostPlatform: EditorStudioExtensionPlatform? = .current,
        speechPublishers: Set<Data> = EditorSpeechExtension.reviewedPublishers
    ) {
        self.speechPublishers = speechPublishers
        self.root = EditorAnimationAuthoringService.canonicalDestination(root)
        self.studioVersion = studioVersion
        self.hostPlatform = hostPlatform
    }

    func inspect(_ archive: URL) throws -> Candidate {
        guard let hostPlatform else { throw EditorStudioExtensionError.incompatiblePackage }
        return try Candidate(archive: archive, studioVersion: studioVersion, host: hostPlatform, speechPublishers: speechPublishers)
    }

    @discardableResult
    func install(_ candidate: Candidate) throws -> InventoryItem {
        let manifest = candidate.manifest
        guard !manifest.isSpeech || speechPublishers.contains(manifest.publisherKey) else { throw EditorStudioExtensionError.invalidPackage }
        guard manifest.platform == hostPlatform else { throw EditorStudioExtensionError.incompatiblePackage }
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
            if manifest.platform == .linuxX64 {
                let programs = manifest.system.map { ($0.programs ?? []).compactMap(\.file) } ?? [manifest.worker]
                for executable in programs {
                    try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stage.appendingPathComponent(executable).path)
                }
            }
            try files.moveItem(at: stage, to: destination)
        }
        let receipt = Receipt(publisherKey: manifest.publisherKey, release: release)
        try JSONEncoder().encode(receipt).write(to: receiptURL, options: .atomic)
        pruneReleases(in: directory, retaining: release)
        return .init(manifest: manifest, schema: candidate.verified.schema, release: release)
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
        let directory = try hold(item)
        defer { relinquish(directory) }
        return try await run(directory.appendingPathComponent(item.manifest.worker))
    }

    /// Keep a verified release alive while any worker still has it open.
    func hold(_ item: InventoryItem) throws -> URL {
        guard try isActive(item) else { throw EditorStudioExtensionError.unavailable }
        let directory = try extensionDirectory(item.id).appendingPathComponent(item.release, isDirectory: true)
        let (verified, _) = try verifiedManifest(at: directory, publisher: item.manifest.publisherKey)
        guard verified.manifest == item.manifest else { throw EditorStudioExtensionError.invalidPackage }
        workers[directory, default: 0] += 1
        return directory
    }

    func relinquish(_ directory: URL) {
        guard let count = workers[directory] else {
            return
        }
        guard count == 1 else {
            workers[directory] = count - 1
            return
        }
        workers.removeValue(forKey: directory)
        let package = directory.deletingLastPathComponent()
        let pointer = package.appendingPathComponent("active.json")
        if !files.fileExists(atPath: pointer.path) {
            pruneReleases(in: package, retaining: nil)
        } else if let active = try? receipt(at: pointer) {
            pruneReleases(in: package, retaining: active.release)
        }
    }

    #if (os(Windows) || os(Linux)) && arch(x86_64)
    /// Recheck the signed inventory in the helper itself. Stage only the
    /// declared adapter and private dependencies in a fresh directory.
    func prepare(_ boot: EditorNativeProtocol.Bootstrap) throws -> EditorSystemManifest.Module {
        let directory = try extensionDirectory(boot.plugin)
        let receipt = try receipt(at: directory.appendingPathComponent("active.json"))
        let release = directory.appendingPathComponent(receipt.release, isDirectory: true)
        guard receipt.publisherKey == boot.publisher, receipt.release == boot.release,
              boot.stage.isFileURL, boot.stage.deletingLastPathComponent().standardizedFileURL.path == directory.path,
              UUID(uuidString: boot.stage.lastPathComponent) != nil else { throw EditorSystemError.denied }
        let (verified, contents) = try verifiedManifest(at: release, publisher: receipt.publisherKey)
        guard verified.manifest.extensionID == boot.plugin,
              let module = verified.manifest.system?.modules?.first(where: { $0.id == boot.module }) else {
            throw EditorSystemError.mismatch
        }
        try files.createDirectory(at: boot.stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        for file in module.dependencies + [module.library] {
            guard let data = contents[file] else { throw EditorSystemError.mismatch }
            try data.write(to: boot.stage.appendingPathComponent(file), options: .withoutOverwriting)
        }
        return module
    }
    #endif

    func toolPackage(for item: InventoryItem) throws -> ToolPackage {
        guard try isActive(item) else { throw EditorStudioExtensionError.unavailable }
        let root = try extensionDirectory(item.id).appendingPathComponent(item.release, isDirectory: true)
        let (verified, contents) = try verifiedManifest(at: root, publisher: item.manifest.publisherKey)
        guard verified.manifest == item.manifest, verified.schema == item.schema else { throw EditorStudioExtensionError.invalidPackage }
        return .init(root: root, verified: verified, contents: contents)
    }

    struct ToolPackage: Sendable {
        let root: URL
        let verified: EditorStudioExtensionManifest.Verified
        let contents: [String: Data]

        init(root: URL, verified: EditorStudioExtensionManifest.Verified, contents: [String: Data]) {
            self.root = root
            self.verified = verified
            self.contents = contents.filter { key, _ in
                ["ui", "png", "jpg", "jpeg", "bmp"].contains(URL(fileURLWithPath: key).pathExtension.lowercased())
            }
        }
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
        let (verified, _) = try verifiedManifest(at: directory.appendingPathComponent(receipt.release, isDirectory: true), publisher: receipt.publisherKey)
        guard verified.manifest.extensionID == id else { throw EditorStudioExtensionError.invalidPackage }
        return .init(manifest: verified.manifest, schema: verified.schema, release: receipt.release)
    }

    private func receipt(at path: URL) throws -> Receipt {
        let data = try EditorStudioExtensionManifest.read(path, limit: 4096)
        let value = try JSONDecoder().decode(Receipt.self, from: data)
        guard value.publisherKey.count == 32, value.release.wholeMatch(of: /[0-9a-f]{64}/) != nil else {
            throw EditorStudioExtensionError.invalidPackage
        }
        return value
    }

    private func verifiedManifest(
        at directory: URL,
        publisher: Data
    ) throws -> (EditorStudioExtensionManifest.Verified, [String: Data]) {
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
        guard let hostPlatform else { throw EditorStudioExtensionError.incompatiblePackage }
        let verified = try EditorStudioExtensionManifest.verify(
            contents,
            keys: [publisher],
            studioVersion: studioVersion,
            host: hostPlatform,
            speechPublishers: speechPublishers
        )
        return (verified, contents)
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
