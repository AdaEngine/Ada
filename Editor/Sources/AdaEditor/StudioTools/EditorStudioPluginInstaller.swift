import AdaScriptCompilerCore
import AdaScripting
import AdaStudioCore
import AdaUIDescription
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

enum EditorStudioPluginInstaller {
    static let archiveLimit = 512 * 1024
    private static let receiptName = ".install-receipt.json"
    private static let storeReceiptKey = "@storeAsset"

    @MainActor
    static func install(
        _ archive: URL,
        in project: URL,
        requiresExisting: Bool = false,
        expectedVersion: String? = nil,
        storeAsset: UUID? = nil,
        replacing: (String, () throws -> Void) throws -> Void = { _, publish in try publish() }
    ) throws -> String {
        if let native = try EditorNativeExtensions.installStoreZIPIfPresent(
            archive, in: project, requiresExisting: requiresExisting, expectedVersion: expectedVersion
        ) {
            return native
        }
        let failure = EditorStudioPluginManifest.Failure.archive
        let archiveBytes = try EditorStudioPluginManifest.readFile(archive, limit: archiveLimit)
        let files: [StudioFile]
        do {
            files = try StudioArchive.decode(
                archiveBytes,
                maximumBytes: archiveLimit,
                maximumFileBytes: EditorStudioPluginManifest.fileLimit,
                maximumFiles: 12,
                regularFilesOnly: true,
                permits: {
                    $0 == EditorStudioPluginManifest.filename || EditorStudioPluginManifest.sourceLayout(of: $0) != nil
                }
            )
        } catch { throw failure }
        guard let manifestFile = files.first(where: { $0.path == EditorStudioPluginManifest.filename }) else { throw failure }
        let manifest = try EditorStudioPluginManifest.decode(manifestFile.data)
        guard manifest.view == nil else { throw EditorStudioPluginManifest.Failure.platform }
        try manifest.validatePackagePaths(files.map(\.path))
        let inputs: [AdaScriptCompilerSource] = try files.filter { $0.path.hasSuffix(".ada") }.map {
            guard let text = String(data: $0.data, encoding: .utf8) else { throw failure }
            return .init(path: $0.path, source: text)
        }
        let sources = try EditorAdaScriptStudioHost.select(inputs)
        let tools = try AdaScriptSchemaParser.parseTools(sources: sources)
        guard tools.count == 1, let schema = tools.first, schema.id == manifest.id,
              manifest.supports(apiVersion: schema.apiVersion, permissions: Set(schema.permissions.map(\.rawValue))) else { throw failure }
        if let system = manifest.system {
            try system.inspect(sources, schema: schema)
            try AdaScriptToolRuntime.inspectSystemTool(sources: sources, schema: schema, studioVersion: EditorAdaScriptStudioHost.version)
            for file in files where file.path.hasSuffix(".ui") {
                guard let text = String(data: file.data, encoding: .utf8) else { throw failure }
                _ = try UISceneDocument.decode(text)
            }
        }
        if let expectedVersion, schema.version != expectedVersion {
            throw EditorCLIError.project("The Store package declares version \(schema.version), expected \(expectedVersion).")
        }
        guard let platform = EditorStudioToolsPlatform.current, schema.platforms.contains(platform),
              platform != .iPadOS || manifest.version == 2 else { throw EditorStudioPluginManifest.Failure.platform }
        let projectRoot = project.resolvingSymlinksInPath().standardizedFileURL
        let root = projectRoot.appendingPathComponent("Tools", isDirectory: true)
        let destination = root.appendingPathComponent(manifest.id, isDirectory: true)
        guard root.resolvingSymlinksInPath().pathComponents == root.pathComponents,
              destination.resolvingSymlinksInPath().pathComponents == destination.pathComponents else { throw failure }
        return try withDirectoryLock(in: root) {
            try installLocked(
                files,
                schema: schema,
                sources: sources,
                manifest: manifest,
                manifestData: manifestFile.data,
                project: projectRoot,
                root: root,
                destination: destination,
                requiresExisting: requiresExisting,
                storeAsset: storeAsset,
                replacing: replacing
            )
        }
    }

    @MainActor
    private static func installLocked(
        _ files: [StudioFile],
        schema: AdaScriptToolSchema,
        sources: [AdaScriptCompilerSource],
        manifest: EditorStudioPluginManifest,
        manifestData: Data,
        project: URL,
        root: URL,
        destination: URL,
        requiresExisting: Bool,
        storeAsset: UUID?,
        replacing: (String, () throws -> Void) throws -> Void
    ) throws -> String {
        guard !EditorSystemGrant.hasSignedPackage(manifest.id) else {
            throw EditorStudioToolDiscovery.Failure(L10n.tr(EditorSystemGrant.duplicate))
        }
        let manager = FileManager.default
        let existing = manager.fileExists(atPath: root.path)
            ? try EditorStudioToolDiscovery.discoverLocked(at: project, in: root).first { $0.schema.id == manifest.id }
            : nil
        if requiresExisting {
            guard let existing, existing.manifest != nil, isManaged(existing) else {
                throw EditorStudioPluginManifest.Failure.destination
            }
        }
        var isUpdate = false
        var provenance = storeAsset
        if manager.fileExists(atPath: destination.path) {
            let previousStore = try? storeID(in: destination)
            if let storeAsset, previousStore != storeAsset {
                throw EditorStudioPluginManifest.Failure.destination
            }
            provenance = provenance ?? previousStore
            let installed = try installedPaths(in: destination)
            if Set(installed) == Set(files.map(\.path)), try files.allSatisfy({
                try EditorStudioPluginManifest.readFile(destination.appendingPathComponent($0.path)) == $0.data
            }) { return manifest.id }
            guard (manifest.version == 2 || manifest.version == 3 && existing?.manifest?.version == 3),
                  let existing, existing.directory.pathComponents == destination.pathComponents,
                  existing.manifest != nil, isNewVersion(schema.version, after: existing.schema.version) else {
                throw EditorStudioPluginManifest.Failure.destination
            }
            _ = try ownedFiles(in: destination)
            isUpdate = true
        } else if existing != nil {
            throw EditorStudioPluginManifest.Failure.destination
        }
        let staging = root.appendingPathComponent(".studio-plugin-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: staging) }
        if files.contains(where: { EditorStudioPluginManifest.sourceLayout(of: $0.path) == .sources }) {
            try manager.createDirectory(at: staging.appendingPathComponent(EditorStudioPluginManifest.sourceDirectory), withIntermediateDirectories: false)
        }
        for file in files {
            try file.data.write(to: staging.appendingPathComponent(file.path), options: .withoutOverwriting)
        }
        var receipt = Dictionary(uniqueKeysWithValues: files.map { ($0.path, fingerprint($0.data)) })
        receipt[storeReceiptKey] = provenance?.uuidString.lowercased()
        try JSONEncoder().encode(receipt).write(to: staging.appendingPathComponent(receiptName), options: .withoutOverwriting)
        var migration: String?
        if manifest.version == 2 {
            let controller = try EditorStudioPluginWorkbenchController(definition: .init(
                schema: schema,
                sources: sources,
                directory: staging,
                manifest: manifest,
                manifestRevision: manifestData.base64EncodedString()
            ))
            let library = EditorStudioPluginLibrary(project: project, controller: controller, pluginID: manifest.id)
            _ = try EditorStudioCollectionSession(host: nil, library: library)
            if let view = existing?.manifest?.view, let directory = controller.layout.legacyDirectory,
               directory == EditorStudioPluginStorage.legacyCollection(for: view) {
                migration = directory
            }
        }
        try replacing(manifest.id) {
            if !isUpdate {
                try manager.moveItem(at: staging, to: destination)
                return
            }
            let backup = root.appendingPathComponent(".studio-update-" + manifest.id, isDirectory: true)
            try manager.moveItem(at: destination, to: backup)
            var published = false
            do {
                try manager.moveItem(at: staging, to: destination)
                published = true
                if let migration {
                    try EditorStudioPluginStorage(project: project, plugin: manifest.id).adoptLegacyCollection(migration)
                }
            } catch {
                if published { try removeManagedDirectory(destination) }
                try manager.moveItem(at: backup, to: destination)
                throw error
            }
            try? removeManagedDirectory(backup)
        }
        return manifest.id
    }

    static func recoverInterruptedUpdates(in root: URL) throws {
        let manager = FileManager.default
        let prefix = ".studio-update-"
        for name in try manager.contentsOfDirectory(atPath: root.path) where name.hasPrefix(prefix) {
            let backup = root.appendingPathComponent(name, isDirectory: true)
            guard backup.resolvingSymlinksInPath().pathComponents == backup.pathComponents,
                  (try? ownedFiles(in: backup)) != nil,
                  let manifest = try? EditorStudioPluginManifest.decode(EditorStudioPluginManifest.readFile(backup.appendingPathComponent(EditorStudioPluginManifest.filename))),
                  name == prefix + manifest.id else { continue }
            let destination = root.appendingPathComponent(manifest.id, isDirectory: true)
            if !(manager.fileExists(atPath: destination.path) || (try? manager.destinationOfSymbolicLink(atPath: destination.path)) != nil) {
                try manager.moveItem(at: backup, to: destination)
            } else if (try? ownedFiles(in: destination)) != nil {
                try removeManagedDirectory(backup)
            }
        }
    }

    private static func isNewVersion(_ candidate: String, after current: String) -> Bool {
        func parse(_ version: String) -> [Int]? {
            let parts = version.split(separator: ".", omittingEmptySubsequences: false)
            let numbers = parts.compactMap { part -> Int? in
                guard part.utf8.allSatisfy({ (48...57).contains($0) }) else {
                    return nil
                }
                return Int(part)
            }
            return parts.count == 3 && numbers.count == 3 ? numbers : nil
        }
        guard let old = parse(current), let new = parse(candidate) else {
            return false
        }
        return old.lexicographicallyPrecedes(new)
    }

    private static func removeManagedDirectory(_ directory: URL) throws {
        let manager = FileManager.default
        let paths = try ownedFiles(in: directory)
        for name in paths { try manager.removeItem(at: directory.appendingPathComponent(name)) }
        if paths.contains(where: { EditorStudioPluginManifest.sourceLayout(of: $0) == .sources }) {
            let sources = directory.appendingPathComponent(EditorStudioPluginManifest.sourceDirectory, isDirectory: true)
            guard try manager.contentsOfDirectory(atPath: sources.path).isEmpty else { throw EditorStudioPluginManifest.Failure.destination }
            try manager.removeItem(at: sources)
        }
        try manager.removeItem(at: directory.appendingPathComponent(receiptName))
        guard try manager.contentsOfDirectory(atPath: directory.path).isEmpty else { throw EditorStudioPluginManifest.Failure.destination }
        try manager.removeItem(at: directory)
    }

    static func uninstall(_ definition: EditorStudioToolDefinition, in project: URL) throws {
        let projectRoot = project.resolvingSymlinksInPath().standardizedFileURL
        let root = projectRoot.appendingPathComponent("Tools", isDirectory: true)
        let directory = root.appendingPathComponent(definition.schema.id, isDirectory: true)
        guard definition.manifest != nil, definition.directory.pathComponents == directory.pathComponents,
              root.resolvingSymlinksInPath().pathComponents == root.pathComponents,
              directory.resolvingSymlinksInPath().pathComponents == directory.pathComponents else {
            throw EditorStudioPluginManifest.Failure.destination
        }
        try withDirectoryLock(in: root) {
            let current = try EditorStudioToolDiscovery.discoverLocked(at: projectRoot, in: root)
                .first { $0.schema.id == definition.schema.id }
            guard current?.signature == definition.signature else { throw EditorStudioPluginManifest.Failure.destination }
            _ = try ownedFiles(in: directory)
            let manager = FileManager.default
            let retired = root.appendingPathComponent(".studio-retired-" + UUID().uuidString, isDirectory: true)
            try manager.moveItem(at: directory, to: retired)
            try removeManagedDirectory(retired)
        }
    }

    static func withDirectoryLock<T>(in root: URL, _ operation: () throws -> T) throws -> T {
        #if os(macOS) || os(Windows) || os(Linux)
        let storage = EditorProjectStore.defaultStorageURL().deletingLastPathComponent()
            .appendingPathComponent("StudioPluginLocks", isDirectory: true)
        // Case folding also unifies spellings on case-insensitive volumes.
        let canonicalPath = root.resolvingSymlinksInPath().standardizedFileURL.path.lowercased()
        let key = SHA256.hash(data: Data(canonicalPath.utf8)).map { String(format: "%02x", $0) }.joined()
        let location = storage.appendingPathComponent(key + ".lock")
        let lock = try EditorCLIBuildLock(at: location, purpose: "Studio plugin", contentionError: UpdateInProgress())
        defer { lock.release() }
        #endif
        return try operation()
    }

    struct UpdateInProgress: LocalizedError {
        var errorDescription: String? { "Studio tools are being read or updated. Retry shortly." }
    }

    static func isManaged(_ definition: EditorStudioToolDefinition) -> Bool {
        (try? ownedFiles(in: definition.directory)) != nil
    }

    private static func receipt(in directory: URL) throws -> [String: String] {
        let file = directory.appendingPathComponent(receiptName)
        return try JSONDecoder().decode([String: String].self, from: EditorStudioPluginManifest.readFile(file))
    }

    private static func storeID(in directory: URL) throws -> UUID? {
        try receipt(in: directory)[storeReceiptKey].flatMap(UUID.init(uuidString:))
    }

    private static func ownedFiles(in directory: URL) throws -> [String] {
        let failure = EditorStudioPluginManifest.Failure.destination
        var digests = try receipt(in: directory)
        if let source = digests.removeValue(forKey: storeReceiptKey), UUID(uuidString: source) == nil { throw failure }
        let installed = try installedPaths(in: directory)
        guard !installed.isEmpty, installed.count <= 12, Set(digests.keys) == Set(installed),
              installed.contains(EditorStudioPluginManifest.filename) else { throw failure }
        for name in installed {
            let data = try EditorStudioPluginManifest.readFile(directory.appendingPathComponent(name))
            guard fingerprint(data) == digests[name] else { throw failure }
        }
        let manifest = try EditorStudioPluginManifest.decode(EditorStudioPluginManifest.readFile(directory.appendingPathComponent(EditorStudioPluginManifest.filename)))
        try manifest.validatePackagePaths(installed)
        return installed
    }

    private static func installedPaths(in directory: URL) throws -> [String] {
        let manager = FileManager.default
        let sources = EditorStudioPluginManifest.sourceDirectory
        let children = try manager.contentsOfDirectory(atPath: directory.path).filter { $0 != receiptName }
        var paths = children.filter { $0 != sources }
        if children.contains(sources) {
            let url = directory.appendingPathComponent(sources, isDirectory: true)
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true,
                  url.resolvingSymlinksInPath().pathComponents == url.pathComponents else { throw EditorStudioPluginManifest.Failure.destination }
            let files = try manager.contentsOfDirectory(atPath: url.path)
            guard !files.isEmpty else { throw EditorStudioPluginManifest.Failure.destination }
            paths += files.map { sources + "/" + $0 }
        }
        return paths
    }

    private static func fingerprint(_ data: Data) -> String {
        Data(SHA256.hash(data: data)).base64EncodedString()
    }
}
