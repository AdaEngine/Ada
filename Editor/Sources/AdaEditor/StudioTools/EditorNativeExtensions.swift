import AdaScriptCompilerCore
import AdaScripting
import AdaStudioCore
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

enum EditorNativeExtensions {
    static let directoryName = "extensions"
    static let indexPath = ".ada/native-extensions.json"
    private static let manifestName = "native-extension.json"
    typealias Platform = AdaScriptNativeExtensionTarget
    static var defaultPlatform: Platform { Platform.current ?? .androidArm64 }
    static let canAuthor = Platform.current == .windowsX64 || Platform.current == .linuxX64 || {
        #if os(macOS)
        true
        #else
        false
        #endif
    }()
    private static let optionalFiles: Set<String> = ["LICENSE", "README.md"]
    static let maxArchive = 64 * 1_024 * 1_024
    private static let maxFile = 16 * 1_024 * 1_024
    private static let maxFiles = 72
    private static let maxPackages = 16

    struct Label: Decodable, Sendable {
        let en: String
        let ru: String?

        var isValid: Bool {
            !en.isEmpty && en.utf8.count <= 120 && (ru?.utf8.count ?? 0) <= 120
        }
    }

    struct IntegerSetting: Decodable, Identifiable, Sendable {
        let id: String
        let label: Label
        let minimum: Int64
        let maximum: Int64

        func accepts(_ value: Int64) -> Bool { value >= minimum && value <= maximum }
    }

    struct LocalDependency: Decodable, Identifiable, Sendable {
        let path: String
        let label: Label
        let sourcePath: String?

        var id: String { path }
    }

    struct Configuration: Sendable {
        let integers: [IntegerSetting]
        let dependencies: [LocalDependency]
        var values: [String: Int64]
        var sources: [String: URL]
    }

    struct Manifest: Decodable, Sendable {
        struct Target: Decodable, Sendable {
            let library: String
            let dependencies: [String]
            let localDependencies: [LocalDependency]?
            var archivePaths: [String] { [library] + dependencies }
            var localPaths: [String] { (localDependencies ?? []).map(\.path) }
            var binaryPaths: [String] { archivePaths + localPaths }
        }

        let schemaVersion: Int
        let id: String
        let name: String
        let version: String
        let abiVersion: Int
        let api: String
        let windowsX64: Target?
        let linuxX64: Target?
        let androidArm64: Target?
        let integerSettings: [IntegerSetting]?

        var integers: [IntegerSetting] { integerSettings ?? [] }
        var platforms: [Platform] { Platform.allCases.filter { target($0) != nil } }

        func target(_ platform: Platform) -> Target? {
            switch platform {
            case .windowsX64: windowsX64
            case .linuxX64: linuxX64
            case .androidArm64: androidArm64
            }
        }

        func requiredTarget(_ platform: Platform) throws -> Target {
            guard let target = target(platform) else { throw Failure.missingTarget(id, platform) }
            return target
        }
    }

    struct Receipt: Codable, Equatable, Identifiable, Sendable {
        let id: String
        let name: String
        let version: String
        let library: String
        let files: [String: String]
        var enabled: Bool = false
        var settings: [String: Int64]?
        var platform: Platform?

        var fingerprint: String {
            EditorNativeExtensions.digest(Data(files.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "\n").utf8))
        }
    }

    struct Candidate: Sendable {
        let manifest: Manifest
        let api: AdaScriptNativeExtensionAPI
        let record: Receipt
        let files: [String: Data]
    }

    struct Declarations: Equatable, Sendable {
        let apis: [String: AdaScriptNativeExtensionAPI]

        static let empty = Self(apis: [:])
        var isEmpty: Bool { apis.isEmpty }

        #if os(Windows) || os(Linux)
        var modulePaths: Set<String> { Set(apis.keys.map { "Libraries/\($0)/\(AdaScriptNativeExtensionAPI.importFilename)" }) }
        #endif

        func modules(attachingTo sources: [AdaScriptCompilerSource]) throws -> [AdaScriptCompilerSource] {
            let modules = try apis.keys.sorted().map { id in
                try apis[id].map { try $0.module(packageID: id) }
            }.compactMap { $0 }
            let existing = Set(sources.map { $0.path.lowercased() })
            if let conflict = modules.first(where: { existing.contains($0.path.lowercased()) }) {
                throw Failure.conflict(conflict.path)
            }
            return modules
        }
    }

    struct Payload: Sendable {
        let entries: [Candidate]
        let managedIDs: [String]

        var declarations: Declarations {
            Declarations(apis: Dictionary(uniqueKeysWithValues: entries.map { ($0.record.id, $0.api) }))
        }

        #if os(Windows) || os(Linux)
        func stage(in project: URL, mode: AdaScriptNativeExtensionSession.RunMode = .exported) throws -> [AdaScriptNativeExtensionSession.Package] {
            guard !entries.isEmpty else {
                return []
            }
            let root = try extensionRoot(project)
            let files = FileManager.default
            try files.createDirectory(at: root, withIntermediateDirectories: true)
            for entry in entries {
                try write(entry.files, in: root.appendingPathComponent(entry.record.id, isDirectory: true))
            }
            try save(entries.map { enabled($0.record) }, in: project)
            return try packages(in: project, mode: mode)
        }

        private func enabled(_ record: Receipt) -> Receipt {
            var record = record
            record.enabled = true
            return record
        }
        #endif

        func packages(in project: URL, mode: AdaScriptNativeExtensionSession.RunMode = .exported) throws -> [AdaScriptNativeExtensionSession.Package] {
            let root = try extensionRoot(project)
            return try entries.map { entry in
                let directory = root.appendingPathComponent(entry.record.id, isDirectory: true)
                let platform = entry.record.platform ?? .windowsX64
                let target = try entry.manifest.requiredTarget(platform)
                let binaries = try target.binaryPaths.map { name in
                    guard let bytes = entry.files[name] else { throw Failure.changed(entry.record.id) }
                    return AdaScriptNativeExtensionSession.Package.Binary(url: directory.appendingPathComponent(name), bytes: bytes)
                }
                return AdaScriptNativeExtensionSession.Package(
                    id: entry.record.id,
                    api: entry.api,
                    library: directory.appendingPathComponent(entry.record.library),
                    binaries: binaries,
                    abi: UInt32(entry.manifest.abiVersion),
                    integerSettings: entry.record.settings ?? [:],
                    mode: mode
                )
            }
        }

        func stageAndroid(in project: URL, assets: URL) throws {
            guard !entries.isEmpty else {
                return
            }
            let directory = project.appendingPathComponent("NativeExtensions/arm64-v8a", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let inventory = try entries.map { entry in
                let target = try entry.manifest.requiredTarget(.androidArm64)
                let binaries = try target.binaryPaths.map { path in
                    guard let bytes = entry.files[path] else { throw Failure.changed(entry.record.id) }
                    let name = URL(fileURLWithPath: path).lastPathComponent
                    try bytes.write(to: directory.appendingPathComponent(name), options: .withoutOverwriting)
                    return AdaScriptNativeExtensionSession.InstalledPackage.Library(name: name, sha256: digest(bytes))
                }
                guard let api = entry.files[entry.manifest.api] else { throw Failure.invalidPackage }
                return AdaScriptNativeExtensionSession.InstalledPackage(
                    id: entry.record.id,
                    apiData: api,
                    library: URL(fileURLWithPath: target.library).lastPathComponent,
                    binaries: binaries,
                    abi: UInt32(entry.manifest.abiVersion),
                    settings: entry.record.settings ?? [:]
                )
            }
            let data = try JSONEncoder().encode(inventory)
            try data.write(to: project.appendingPathComponent("NativeExtensions/inventory.json"), options: .withoutOverwriting)
            try data.write(to: assets.appendingPathComponent("native-extension-inventory.json"), options: .withoutOverwriting)
        }
    }

    struct Launch {
        let declarations: Declarations
        let packages: [AdaScriptNativeExtensionSession.Package]

        init(payload: Payload, project: URL, runtimeDirectory: URL, mode: AdaScriptNativeExtensionSession.RunMode = .exported) throws {
            declarations = payload.declarations
            guard !payload.entries.isEmpty else {
                packages = []
                return
            }
            try checkRuntimeFilenames(payload, runtimeNames: runtimeLibraryNames(in: runtimeDirectory))
            packages = try payload.packages(in: project, mode: mode)
        }

        func start() throws -> AdaScriptNativeExtensionSession? {
            guard !packages.isEmpty else {
                return nil
            }
            return try AdaScriptNativeExtensionSession.start(packages)
        }
    }

    enum Failure: LocalizedError {
        case invalidPackage
        case unsupported
        case missingTarget(String, Platform)
        case changed(String)
        case approval(String)
        case approvalStorage(String)
        case approvalChanged(String)
        case conflict(String)
        case invalidBinary(String)
        case invalidImports(String)
        case incompatibleABI(Int)
        case missingSetting(String)
        case missingDependency(String)
        case configureAfterUpdate(String)
        case needsWindowPlay

        var message: EditorLocalizedMessage {
            switch self {
            case .invalidPackage: "The native extension package is invalid."
            case .unsupported: "This build does not support native extensions for the selected game."
            case let .missingTarget(id, platform): "Native extension \(id) has no payload for \(platform.rawValue)."
            case let .changed(id): "Native extension files changed. Reinstall \(id)."
            case let .approval(id): "Review and approve the native extension \(id) on this computer."
            case let .approvalStorage(id): "Could not save local approval for the native extension \(id)."
            case let .approvalChanged(id): "Native extension \(id) changed during review. Review it again."
            case let .conflict(name): "Native extension name conflict: \(name)"
            case let .invalidBinary(path): "Invalid native extension library: \(path)"
            case let .invalidImports(path): "The library \(path) imports an undeclared or unavailable dependency."
            case let .incompatibleABI(version): "This native extension requires ABI version \(version). This build supports versions 1 and 2."
            case let .missingSetting(name): "Enter a valid value for the native extension setting \(name)."
            case let .missingDependency(name): "Choose the required native extension dependency \(name)."
            case let .configureAfterUpdate(id): "Disable \(id) before updating it, then configure the new version."
            case .needsWindowPlay: "Use Window Play for projects with native extensions."
            }
        }

        var errorDescription: String? {
            let value = message
            return value.arguments.enumerated().reduce(value.key) { text, item in
                text.replacingOccurrences(of: "{\(item.offset)}", with: item.element)
            }
        }
    }

    private struct Index: Codable {
        var version = 1
        let packages: [Receipt]
    }

    static func preview(zip: URL) throws -> Candidate {
        guard canAuthor else { throw Failure.unsupported }
        let bytes = try EditorStudioPluginManifest.readFile(zip, limit: maxArchive)
        let files = try StudioArchive.decode(
            bytes,
            maximumBytes: maxArchive,
            maximumFileBytes: maxFile,
            maximumFiles: maxFiles,
            regularFilesOnly: true,
            permits: validPath
        )
        return try candidate(Dictionary(uniqueKeysWithValues: files.map { ($0.path, $0.data) }))
    }

    @MainActor
    static func installStoreZIPIfPresent(_ url: URL, in project: URL, requiresExisting: Bool, expectedVersion: String?) throws -> String? {
        guard canAuthor else {
            return nil
        }
        let bytes = try EditorStudioPluginManifest.readFile(url, limit: maxArchive)
        guard let files = try? StudioArchive.decode(
            bytes,
            maximumBytes: maxArchive,
            maximumFileBytes: maxFile,
            maximumFiles: maxFiles,
            regularFilesOnly: true,
            permits: { _ in true }
        ), files.contains(where: { $0.path == manifestName }) else {
            return nil
        }
        guard try ProjectSystem.loadProject(at: project).build.system.isAdaScript else { throw Failure.unsupported }
        let package = try candidate(Dictionary(uniqueKeysWithValues: files.map { ($0.path, $0.data) }))
        guard expectedVersion == nil || expectedVersion == package.record.version else {
            throw Failure.changed(package.record.id)
        }
        try install(package, in: project, requiresExisting: requiresExisting)
        return package.record.id
    }

    static func receipts(in project: URL) throws -> [Receipt] {
        let root = project.resolvingSymlinksInPath().standardizedFileURL
        let url = root.appendingPathComponent(indexPath)
        guard exists(url) else {
            return []
        }
        let index = try JSONDecoder().decode(Index.self, from: read(indexPath, in: root, limit: 128 * 1024))
        guard index.version == 1, index.packages.count <= maxPackages,
              Set(index.packages.map(\.id)).count == index.packages.count,
              index.packages.allSatisfy({ entry in
                  AdaScriptNativeExtensionAPI.isPackageID(entry.id) && entry.files.count <= maxFiles &&
                  entry.files[manifestName] != nil && binary(entry.library) &&
                  entry.files.keys.allSatisfy(validPath)
              }) else { throw Failure.invalidPackage }
        return index.packages.sorted { $0.id < $1.id }
    }

    static func isApproved(_ record: Receipt, in project: URL, platform: Platform = defaultPlatform) -> Bool {
        guard let approval = try? resolvedApproval(record, in: project, platform: platform) else {
            return false
        }
        return hasApproval(approval, in: project)
    }

    private static func hasApproval(_ record: Receipt, in project: URL) -> Bool {
        let url = approvalURL(record, project: project)
        let data = try? read(url.lastPathComponent, in: url.deletingLastPathComponent(), limit: 64)
        return data == approvalData(record)
    }

    static func hasEnabled(in project: URL) throws -> Bool {
        try receipts(in: project).contains(where: \.enabled)
    }

    static func manifest(for record: Receipt, in project: URL) throws -> Manifest {
        let directory = try extensionRoot(project).appendingPathComponent(record.id, isDirectory: true)
        return try decodeManifest(pinned(manifestName, for: record, in: directory, limit: 64 * 1024))
    }

    static func configuration(for record: Receipt, in project: URL, platform: Platform = defaultPlatform) throws -> Configuration {
        let manifest = try manifest(for: record, in: project)
        let sources = localSources(for: record.id, in: project, platform: platform).mapValues { URL(fileURLWithPath: $0) }
        return Configuration(
            integers: manifest.integers,
            dependencies: try manifest.requiredTarget(platform).localDependencies ?? [],
            values: retainedSettings(record.settings ?? [:], for: manifest),
            sources: sources
        )
    }

    static func configure(_ draft: Configuration, for record: Receipt, in project: URL, platform: Platform = defaultPlatform) throws {
        let root = try extensionRoot(project)
        try EditorStudioPluginInstaller.withDirectoryLock(in: root) {
            var records = try receipts(in: project)
            guard let index = records.firstIndex(of: record) else { throw Failure.changed(record.id) }
            let directory = root.appendingPathComponent(record.id, isDirectory: true)
            let package = try verify(record, at: directory)
            try validateSettings(draft.values, for: package.manifest)
            let selected = draft.sources.mapValues(\.path)
            _ = try resolveLocalDependencies(package, project: project, platform: platform, settings: draft.values, sources: selected)
            records[index].settings = draft.values.isEmpty ? nil : draft.values
            try save(records, in: project)
            UserDefaults.standard.set(selected, forKey: settingsKey(record.id, in: project, platform: platform))
        }
    }

    static func snapshotDirectory(for session: UUID) -> URL {
        FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("ada-x-" + session.uuidString.prefix(12), isDirectory: true)
    }

    static func declarations(in project: URL) throws -> Declarations {
        let records = try receipts(in: project).filter(\.enabled)
        guard !records.isEmpty else {
            return .empty
        }
        let root = try extensionRoot(project)
        var apis: [String: AdaScriptNativeExtensionAPI] = [:]
        var namespaces = Set(AdaScriptTypeEnvironment.standard.members.keys)
        for record in records {
            let location = root.appendingPathComponent(record.id, isDirectory: true)
            let manifest = try decodeManifest(pinned(manifestName, for: record, in: location, limit: 64 * 1024))
            guard manifest.id == record.id, manifest.version == record.version else { throw Failure.changed(record.id) }
            let api = try AdaScriptNativeExtensionAPI.decode(pinned(manifest.api, for: record, in: location, limit: 64 * 1024))
            guard namespaces.insert(api.namespace).inserted else { throw Failure.conflict(api.namespace) }
            apis[record.id] = api
        }
        return Declarations(apis: apis)
    }

    static func payload(in project: URL, needsApproval: Bool, platform: Platform = defaultPlatform) throws -> Payload {
        let records = try receipts(in: project)
        guard records.contains(where: \.enabled) else {
            return Payload(entries: [], managedIDs: records.map(\.id))
        }
        if !needsApproval, Platform.current != platform { throw Failure.unsupported }
        let root = try extensionRoot(project)
        func readPayload() throws -> Payload {
            let current = try receipts(in: project)
            let packages = try current.filter(\.enabled).map { entry in
                let package = try verify(entry, at: root.appendingPathComponent(entry.id, isDirectory: true), platform: needsApproval ? nil : platform)
                guard needsApproval else {
                    try validateSettings(package.record.settings ?? [:], for: package.manifest)
                    return package
                }
                let resolved = try resolveLocalDependencies(package, project: project, platform: platform)
                guard hasApproval(resolved.record, in: project) else { throw Failure.approval(entry.id) }
                return resolved
            }
            try checkConflicts(packages, platform: platform)
            return Payload(entries: packages, managedIDs: current.map(\.id))
        }
        return try needsApproval ? EditorStudioPluginInstaller.withDirectoryLock(in: root, readPayload) : readPayload()
    }

    static func install(
        _ package: Candidate,
        in project: URL,
        approveReplacement: Bool = false,
        approvedFingerprint: String? = nil,
        requiresExisting: Bool = false,
        platform: Platform = defaultPlatform
    ) throws {
        let root = try extensionRoot(project)
        let files = FileManager.default
        try EditorStudioPluginInstaller.withDirectoryLock(in: root) {
            var records = try receipts(in: project)
            let index = records.firstIndex(where: { $0.id == package.record.id })
            var record = package.record
            var approval: Receipt?
            let destination = root.appendingPathComponent(record.id, isDirectory: true)
            let replacing = exists(destination)
            if let index {
                let old = records[index]
                let retained = retainedSettings(old.settings ?? [:], for: package.manifest)
                record.settings = retained.isEmpty ? nil : retained
                if old.fingerprint == record.fingerprint {
                    if (try? verify(old, at: destination)) != nil {
                        return
                    }
                    _ = try inventoriedPaths(old, at: destination)
                } else {
                    _ = try verify(old, at: destination)
                    guard try version(old.version).lexicographicallyPrecedes(version(record.version)) else {
                        throw Failure.changed(record.id)
                    }
                    if old.enabled {
                        guard approveReplacement else { throw Failure.approval(record.id) }
                        let resolved = try replacementPayload(package, retaining: old, in: project, platform: platform)
                        try requireReviewMatch(resolved, fingerprint: approvedFingerprint)
                        try checkEnabled(records, plus: package, in: root, platform: platform)
                        approval = resolved.record
                    }
                }
                record.enabled = old.enabled
                records[index] = record
            } else {
                guard !requiresExisting, records.count < maxPackages, !exists(destination) else { throw Failure.conflict(record.id) }
                records.append(record)
            }
            try files.createDirectory(at: root, withIntermediateDirectories: true)
            let stage = transaction(root, prefix: ".s-")
            let backup = transaction(root, prefix: ".b-")
            defer { try? files.removeItem(at: stage) }
            try write(package.files, in: stage)
            if replacing { try files.moveItem(at: destination, to: backup) }
            do {
                try files.moveItem(at: stage, to: destination)
                do {
                    try save(records, in: project, approving: approval)
                } catch {
                    try files.moveItem(at: destination, to: stage)
                    throw error
                }
            } catch {
                if replacing { try files.moveItem(at: backup, to: destination) }
                throw error
            }
            if replacing { try? files.removeItem(at: backup) }
        }
    }

    static func setEnabled(
        _ enabled: Bool,
        record: Receipt,
        in project: URL,
        approveNew: Bool = false,
        approvedFingerprint: String? = nil,
        platform: Platform = defaultPlatform
    ) throws {
        let root = try extensionRoot(project)
        try EditorStudioPluginInstaller.withDirectoryLock(in: root) {
            var records = try receipts(in: project)
            guard let index = records.firstIndex(of: record) else { throw Failure.changed(record.id) }
            var approval: Receipt?
            if enabled {
                let package = try verify(record, at: root.appendingPathComponent(record.id, isDirectory: true))
                let resolved = try resolveLocalDependencies(package, project: project, platform: platform)
                guard approveNew || hasApproval(resolved.record, in: project) else { throw Failure.approval(record.id) }
                if approveNew {
                    try requireReviewMatch(resolved, fingerprint: approvedFingerprint)
                    approval = resolved.record
                }
                try checkEnabled(records, plus: package, in: root, platform: platform)
            }
            records[index].enabled = enabled
            try save(records, in: project, approving: approval)
        }
    }

    static func remove(_ record: Receipt, in project: URL) throws {
        let root = try extensionRoot(project)
        try EditorStudioPluginInstaller.withDirectoryLock(in: root) {
            var records = try receipts(in: project)
            guard let index = records.firstIndex(of: record) else { throw Failure.changed(record.id) }
            let directory = root.appendingPathComponent(record.id, isDirectory: true)
            _ = try inventoriedPaths(record, at: directory)
            let hasFiles = exists(directory)
            let backup = transaction(root, prefix: ".b-")
            if hasFiles { try FileManager.default.moveItem(at: directory, to: backup) }
            do {
                records.remove(at: index)
                try save(records, in: project)
            } catch {
                if hasFiles { try FileManager.default.moveItem(at: backup, to: directory) }
                throw error
            }
            if hasFiles { try? FileManager.default.removeItem(at: backup) }
            for platform in Platform.allCases {
                try? FileManager.default.removeItem(at: approvalURL(record.id, project: project, platform: platform))
                UserDefaults.standard.removeObject(forKey: settingsKey(record.id, in: project, platform: platform))
            }
        }
    }

    static func runtimeLibraryNames(in directory: URL) throws -> [String] {
        let files = FileManager.default
        let names = try files.contentsOfDirectory(atPath: directory.path)
        let libraries = directory.appendingPathComponent("lib", isDirectory: true)
        guard files.fileExists(atPath: libraries.path) else {
            return names
        }
        return try names + files.contentsOfDirectory(atPath: libraries.path)
    }

    static func checkRuntimeFilenames(_ payload: Payload, runtimeNames: [String]) throws {
        let names = Set(runtimeNames.map { $0.lowercased() })
        for entry in payload.entries {
            let platform = entry.record.platform ?? .windowsX64
            let target = try entry.manifest.requiredTarget(platform)
            for path in target.binaryPaths {
                let name = String(path.dropFirst(platform.folder.count)).lowercased()
                guard !names.contains(name) else { throw Failure.conflict(name) }
            }
        }
    }

    private static func checkEnabled(_ records: [Receipt], plus candidate: Candidate, in root: URL, platform: Platform) throws {
        let otherPackages = try records.filter { $0.enabled && $0.id != candidate.record.id }.map {
            try verify($0, at: root.appendingPathComponent($0.id, isDirectory: true))
        }
        try checkConflicts(otherPackages + [candidate], platform: platform)
    }

    private static func checkConflicts(_ candidates: [Candidate], platform: Platform) throws {
        var namespaces = Set(AdaScriptTypeEnvironment.standard.members.keys)
        var binaries: Set<String> = []
        for candidate in candidates {
            guard namespaces.insert(candidate.api.namespace).inserted else { throw Failure.conflict(candidate.api.namespace) }
            for path in candidate.manifest.target(platform)?.binaryPaths ?? [] {
                let name = path.dropFirst(platform.folder.count).lowercased()
                guard binaries.insert(name).inserted else { throw Failure.conflict(name) }
            }
        }
    }

    private static func extensionRoot(_ project: URL) throws -> URL {
        let root = project.resolvingSymlinksInPath().standardizedFileURL.appendingPathComponent(directoryName, isDirectory: true)
        try requireUnlinked(root)
        return root
    }

    private static func verify(_ record: Receipt, at directory: URL, platform: Platform? = nil) throws -> Candidate {
        let paths = try inventoriedPaths(record, at: directory)
        guard paths == Set(record.files.keys) else { throw Failure.changed(record.id) }
        var files: [String: Data] = [:]
        var total = 0
        for path in paths {
            let data = try pinned(path, for: record, in: directory, limit: maxFile)
            total += data.count
            guard total <= maxArchive else { throw Failure.invalidPackage }
            files[path] = data
        }
        if let platform, (record.platform ?? .windowsX64) != platform { throw Failure.missingTarget(record.id, platform) }
        let package = try candidate(files, platform: platform, settings: record.settings)
        guard package.record.id == record.id, package.record.version == record.version,
              package.record.library == record.library else { throw Failure.changed(record.id) }
        return package
    }

    private static func inventoriedPaths(_ record: Receipt, at directory: URL) throws -> Set<String> {
        try requireUnlinked(directory)
        guard exists(directory) else {
            return []
        }
        guard let contents = FileManager.default.enumerator(
            at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: []
        ) else { throw Failure.changed(record.id) }
        var paths: Set<String> = []
        for case let file as URL in contents {
            let relative = file.pathComponents.dropFirst(directory.pathComponents.count).joined(separator: "/")
            try requireUnlinked(file)
            let values = try file.resourceValues(forKeys: [.isDirectoryKey])
            if values.isDirectory == true {
                guard relative == "bin" || Platform.allCases.contains(where: { relative + "/" == $0.folder }) else { throw Failure.changed(record.id) }
                continue
            }
            guard record.files[relative] != nil else { throw Failure.conflict(relative) }
            paths.insert(relative)
        }
        return paths
    }

    static func approvalFingerprint(_ record: Receipt, in project: URL, platform: Platform = defaultPlatform) throws -> String {
        try resolvedApproval(record, in: project, platform: platform).fingerprint
    }

    static func approvalFingerprint(_ package: Candidate, in project: URL, platform: Platform = defaultPlatform) throws -> String {
        let existing = try receipts(in: project).first { $0.id == package.record.id }
        if let existing {
            return try replacementPayload(package, retaining: existing, in: project, platform: platform).record.fingerprint
        }
        return try resolveLocalDependencies(package, project: project, platform: platform).record.fingerprint
    }

    private static func resolvedApproval(_ record: Receipt, in project: URL, platform: Platform) throws -> Receipt {
        let directory = try extensionRoot(project).appendingPathComponent(record.id, isDirectory: true)
        return try resolveLocalDependencies(verify(record, at: directory), project: project, platform: platform).record
    }

    private static func requireReviewMatch(_ package: Candidate, fingerprint: String?) throws {
        if (fingerprint != nil || package.manifest.target(package.record.platform ?? .windowsX64)?.localDependencies?.isEmpty == false), package.record.fingerprint != fingerprint {
            throw Failure.approvalChanged(package.record.id)
        }
    }

    private static func settingsKey(_ id: String, in project: URL, platform: Platform) -> String {
        "AdaStudio.NativeExtensionSources." + approvalURL(id, project: project, platform: platform).lastPathComponent
    }

    private static func localSources(for id: String, in project: URL, platform: Platform) -> [String: String] {
        UserDefaults.standard.dictionary(forKey: settingsKey(id, in: project, platform: platform)) as? [String: String] ?? [:]
    }

    private static func retainedSettings(_ values: [String: Int64], for manifest: Manifest) -> [String: Int64] {
        var retained: [String: Int64] = [:]
        for setting in manifest.integers {
            if let value = values[setting.id], setting.accepts(value) { retained[setting.id] = value }
        }
        return retained
    }

    private static func replacementPayload(_ package: Candidate, retaining old: Receipt, in project: URL, platform: Platform) throws -> Candidate {
        do {
            return try resolveLocalDependencies(
                package, project: project, platform: platform, settings: retainedSettings(old.settings ?? [:], for: package.manifest)
            )
        } catch Failure.missingSetting(_) {
            throw Failure.configureAfterUpdate(package.record.id)
        } catch Failure.missingDependency(_) {
            throw Failure.configureAfterUpdate(package.record.id)
        }
    }

    private static func validateSettings(_ values: [String: Int64], for manifest: Manifest) throws {
        for setting in manifest.integers {
            guard let value = values[setting.id], setting.accepts(value) else {
                throw Failure.missingSetting(setting.label.en)
            }
        }
        guard Set(values.keys) == Set(manifest.integers.map(\.id)) else { throw Failure.invalidPackage }
    }

    private static func resolveLocalDependencies(
        _ package: Candidate, project: URL, platform: Platform, settings: [String: Int64]? = nil, sources: [String: String]? = nil
    ) throws -> Candidate {
        let values = settings ?? package.record.settings ?? [:]
        try validateSettings(values, for: package.manifest)
        let target = try package.manifest.requiredTarget(platform)
        let selections = sources ?? localSources(for: package.record.id, in: project, platform: platform)
        let included = Set([manifestName, package.manifest.api] + target.archivePaths).union(optionalFiles)
        var files = package.files.filter { included.contains($0.key) }
        for dependency in target.localDependencies ?? [] {
            guard let selected = selections[dependency.id] else { throw Failure.missingDependency(dependency.label.en) }
            let selection = URL(fileURLWithPath: selected)
            let file = dependency.sourcePath.map { selection.appendingPathComponent($0) } ?? selection
            do {
                files[dependency.path] = try read(file.lastPathComponent, in: file.deletingLastPathComponent(), limit: maxFile)
            } catch {
                throw Failure.missingDependency(dependency.label.en)
            }
        }
        return try candidate(files, platform: platform, settings: values.isEmpty ? nil : values)
    }

    private static func candidate(_ files: [String: Data], platform: Platform? = nil, settings: [String: Int64]? = nil) throws -> Candidate {
        guard let manifestData = files[manifestName] else { throw Failure.invalidPackage }
        let manifest = try decodeManifest(manifestData)
        let platforms = platform.map { [$0] } ?? manifest.platforms
        let targets = try platforms.map { try manifest.requiredTarget($0) }
        let binaries = targets.flatMap { platform == nil ? $0.archivePaths : $0.binaryPaths }
        let paths = Set([manifestName, manifest.api] + binaries)
        guard paths.isSubset(of: Set(files.keys)), Set(files.keys).isSubset(of: paths.union(optionalFiles)),
              files.values.reduce(0, { $0 + $1.count }) <= maxArchive,
              let apiData = files[manifest.api], let library = targets.first?.library else { throw Failure.invalidPackage }
        let api = try AdaScriptNativeExtensionAPI.decode(apiData)
        for (selected, target) in zip(platforms, targets) {
            let dependencyNames = target.binaryPaths.dropFirst().map { String($0.dropFirst(selected.folder.count)) }
            let orderedDependencies = Array(target.binaryPaths.dropFirst())
            for path in platform == nil ? target.archivePaths : target.binaryPaths {
                guard let content = files[path] else { throw Failure.invalidBinary(path) }
                let isEntry = path == target.library
                if selected == .windowsX64 {
                    // A non-Windows editor may install a mixed archive for its other targets.
                    // Windows loads only after its own PE validation and approval.
                    guard AdaScriptNativeExtensionSession.canInspectWindowsImage || platform == nil else { throw Failure.unsupported }
                    if AdaScriptNativeExtensionSession.canInspectWindowsImage {
                        guard AdaScriptNativeExtensionSession.approvesWindowsImage(content, isEntry: isEntry, abi: UInt32(manifest.abiVersion)) else {
                            throw Failure.invalidBinary(path)
                        }
                        guard AdaScriptNativeExtensionSession.validatesWindowsImports(content, privateLibraries: dependencyNames) else {
                            throw Failure.invalidImports(path)
                        }
                    }
                } else {
                    let name = String(path.dropFirst(selected.folder.count))
                    let allowedDependencies = isEntry || platform == nil ? dependencyNames :
                        orderedDependencies.prefix(while: { $0 != path }).map { String($0.dropFirst(selected.folder.count)) }
                    guard AdaScriptNativeExtensionSession.validatesELF(
                        content,
                        target: selected,
                        entryABI: isEntry ? UInt32(manifest.abiVersion) : 0,
                        privateLibraries: allowedDependencies,
                        filename: name
                    ) else { throw Failure.invalidBinary(path) }
                }
            }
        }
        let record = Receipt(
            id: manifest.id,
            name: manifest.name,
            version: manifest.version,
            library: library,
            files: files.mapValues(digest),
            settings: settings,
            platform: platform
        )
        return Candidate(manifest: manifest, api: api, record: record, files: files)
    }

    private static func decodeManifest(_ data: Data) throws -> Manifest {
        guard data.count <= 64 * 1024, let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              manifest.schemaVersion == 1, !manifest.platforms.isEmpty,
              AdaScriptNativeExtensionAPI.isPackageID(manifest.id), !manifest.name.isEmpty, manifest.name.utf8.count <= 120,
              manifest.api != manifestName, text(manifest.api), manifest.integers.count <= 8,
              manifest.integers.allSatisfy({ filename($0.id) && $0.label.isValid && $0.minimum <= $0.maximum }),
              Set(manifest.integers.map(\.id)).count == manifest.integers.count,
              manifest.abiVersion != 1 || manifest.integers.isEmpty else { throw Failure.invalidPackage }
        guard manifest.abiVersion == 1 || manifest.abiVersion == 2 else { throw Failure.incompatibleABI(manifest.abiVersion) }
        for platform in manifest.platforms {
            let target = try manifest.requiredTarget(platform)
            let local = target.localDependencies ?? []
            guard target.dependencies.count <= 12, local.count <= 8,
                  local.allSatisfy({ $0.label.isValid && validSourcePath($0.sourcePath) }),
                  manifest.abiVersion != 1 || local.isEmpty,
                  target.binaryPaths.allSatisfy({ binary($0, platform: platform) }),
                  Set(target.binaryPaths.map { $0.lowercased() }).count == target.binaryPaths.count else { throw Failure.invalidPackage }
        }
        _ = try version(manifest.version)
        return manifest
    }

    private static func validSourcePath(_ path: String?) -> Bool {
        guard let path else {
            return true
        }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        return path.utf8.count <= 240 && components.count <= 8 && components.allSatisfy { filename(String($0)) }
    }

    private static func validPath(_ name: String) -> Bool {
        name == manifestName || optionalFiles.contains(name) || text(name) || binary(name)
    }

    private static func text(_ name: String) -> Bool { filename(name) && name.hasSuffix(".json") }

    private static func binary(_ path: String) -> Bool {
        Platform.allCases.contains { binary(path, platform: $0) }
    }

    private static func binary(_ path: String, platform: Platform) -> Bool {
        guard path.hasPrefix(platform.folder) else {
            return false
        }
        let name = String(path.dropFirst(platform.folder.count))
        guard filename(name) else {
            return false
        }
        if platform == .windowsX64 {
            let normalized = name.lowercased()
            return normalized.hasSuffix(".dll") && !normalized.hasPrefix("api-ms-win-") && !normalized.hasPrefix("ext-ms-win-")
        }
        return name.hasPrefix("lib") && name.hasSuffix(".so")
    }

    private static func filename(_ name: String) -> Bool {
        let allowed = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_."
        let stem = name.split(separator: ".").first?.uppercased() ?? ""
        let reserved = ["CON", "PRN", "AUX", "NUL"] + (1...9).flatMap { ["COM\($0)", "LPT\($0)"] }
        return !name.isEmpty && name.utf8.count <= 72 && name.first != "." && name.last != "." &&
            name.allSatisfy { allowed.contains($0) } && !reserved.contains(stem)
    }

    private static func version(_ text: String) throws -> [UInt32] {
        let elements = text.split(separator: ".", omittingEmptySubsequences: false)
        let values = elements.compactMap { UInt32($0) }
        guard elements.count == 3, values.count == 3, values.map(String.init).joined(separator: ".") == text else { throw Failure.invalidPackage }
        return values
    }

    private static func read(_ path: String, in directory: URL, limit: Int) throws -> Data {
        let url = directory.appendingPathComponent(path).standardizedFileURL
        try requireUnlinked(url)
        return try EditorStudioPluginManifest.readFile(url, limit: limit)
    }

    private static func pinned(_ path: String, for record: Receipt, in directory: URL, limit: Int) throws -> Data {
        guard let expected = record.files[path], validPath(path) else { throw Failure.changed(record.id) }
        let bytes = try read(path, in: directory, limit: limit)
        guard digest(bytes) == expected else { throw Failure.changed(record.id) }
        return bytes
    }

    private static func requireUnlinked(_ url: URL) throws {
        let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey])
        let canonical = url.standardizedFileURL
        if values?.isSymbolicLink == true || canonical.resolvingSymlinksInPath().path != canonical.path {
            throw Failure.invalidPackage
        }
    }

    private static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
            || (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    private static func save(_ packages: [Receipt], in project: URL, approving record: Receipt? = nil) throws {
        let root = project.resolvingSymlinksInPath().standardizedFileURL
        let target = root.appendingPathComponent(indexPath)
        try requireUnlinked(target.deletingLastPathComponent())
        try requireUnlinked(target)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        let index = try encoder.encode(Index(packages: packages.sorted { $0.id < $1.id }))
        let newApproval = try record.flatMap { try recordApproval($0, in: project) }
        do {
            try index.write(to: target, options: .atomic)
        } catch {
            newApproval?.undo()
            throw error
        }
    }

    private static func write(_ data: [String: Data], in directory: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        for (path, bytes) in data {
            let destination = directory.appendingPathComponent(path)
            try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: destination, options: .withoutOverwriting)
        }
    }

    private static func transaction(_ root: URL, prefix: String) -> URL {
        root.appendingPathComponent(prefix + UUID().uuidString.prefix(8), isDirectory: true)
    }

    private static func digest(_ data: Data) -> String {
        Data(SHA256.hash(data: data)).base64EncodedString()
    }

    private struct ApprovalWrite {
        let url: URL
        let previous: Data?

        func undo() {
            if let previous {
                try? previous.write(to: url, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    private static func approvalData(_ record: Receipt) -> Data {
        Data(record.fingerprint.utf8)
    }

    private static func approvalURL(_ record: Receipt, project: URL) -> URL {
        approvalURL(record.id, project: project, platform: record.platform ?? .windowsX64)
    }

    private static func approvalURL(_ id: String, project: URL, platform: Platform) -> URL {
        let local = EditorHostTools.environmentValue("LOCALAPPDATA").map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let path = project.resolvingSymlinksInPath().standardizedFileURL.path.replacingOccurrences(of: "\\", with: "/")
        let address = platform == .windowsX64 ? "\(path)\n\(id)" : "\(path)\n\(id)\n\(platform.rawValue)"
        let key = SHA256.hash(data: Data(address.utf8))
            .map { String(format: "%02x", $0) }.joined()
        return local.appendingPathComponent("AdaStudio/NativeExtensionApprovals", isDirectory: true).appendingPathComponent(key)
    }

    private static func recordApproval(_ record: Receipt, in project: URL) throws -> ApprovalWrite? {
        guard !hasApproval(record, in: project) else {
            return nil
        }
        let url = approvalURL(record, project: project)
        let directory = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try requireUnlinked(directory)
            try requireUnlinked(url)
            let previous = exists(url) ? try read(url.lastPathComponent, in: directory, limit: 64) : nil
            try approvalData(record).write(to: url, options: .atomic)
            return ApprovalWrite(url: url, previous: previous)
        } catch {
            throw Failure.approvalStorage(record.id)
        }
    }
}
