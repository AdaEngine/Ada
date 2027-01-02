import AdaEngine
import AdaScriptCompilerCore
import AdaStudioCore
import Crypto
import Foundation

enum EditorStudioExtensionPlatform: String, Decodable, Equatable, Sendable {
    case windowsX64 = "windows-x64"
    case linuxX64 = "linux-x64"

    static var current: Self? {
        #if os(Windows) && arch(x86_64)
        .windowsX64
        #elseif os(Linux) && arch(x86_64)
        .linuxX64
        #else
        nil
        #endif
    }

    var toolPlatform: AdaScriptToolPlatform {
        switch self {
        case .windowsX64: .windows
        case .linuxX64: .linux
        }
    }

    func recognizesExecutable(_ data: Data) -> Bool {
        let header = Array(data.prefix(64))
        guard header.count == 64 else {
            return false
        }
        switch self {
        case .linuxX64:
            return header.starts(with: [0x7f, 0x45, 0x4c, 0x46, 2, 1, 1]) &&
                (header[16] == 2 || header[16] == 3) && header[17] == 0 && header[18] == 0x3e && header[19] == 0
        case .windowsX64:
            let offset = Int(header[60]) | Int(header[61]) << 8 | Int(header[62]) << 16 | Int(header[63]) << 24
            guard header.starts(with: [0x4d, 0x5a]), offset >= 64, offset <= data.count - 26 else {
                return false
            }
            let index = data.startIndex + offset
            let pe = Array(data[index..<(index + 26)])
            return pe.starts(with: [0x50, 0x45, 0, 0, 0x64, 0x86]) &&
                pe[22] & 2 != 0 && pe[23] & 0x20 == 0 && pe[24] == 0x0b && pe[25] == 2
        }
    }
}

struct EditorStudioExtensionManifest: Decodable, Equatable, Sendable {
    struct Verified: Sendable {
        let manifest: EditorStudioExtensionManifest
        let schema: AdaScriptToolSchema
        let sources: [AdaScriptCompilerSource]
        var studioVersion: AdaScriptVersion?
    }

    static let protocolVersion = 4
    static let systemProtocolVersion = 5
    static let jobProtocolVersion = 3
    static let maximumBytes = 128 * 1024 * 1024
    static let maximumFiles = 64
    static let metadata: Set<String> = ["manifest.json", "manifest.sig"]

    let extensionID: String
    let version: String
    let minimumStudioVersion: String
    let platform: EditorStudioExtensionPlatform
    let protocolVersion: Int
    let worker: String
    let entryPoint: String
    let transport: String
    let capability: String
    let publisherKey: Data
    let files: [String: String]
    let system: EditorSystemManifest?

    var publisherFingerprint: String { Self.digest(publisherKey) }

    static func open(_ file: URL) throws -> [String: Data] {
        let archive = try read(file, limit: maximumBytes)
        guard let entries = try? StudioArchive.decode(
            archive,
            maximumBytes: maximumBytes,
            maximumFileBytes: maximumBytes,
            maximumFiles: maximumFiles,
            regularFilesOnly: true,
            permits: validFilename
        ) else { throw EditorStudioExtensionError.invalidPackage }
        return Dictionary(uniqueKeysWithValues: entries.map { ($0.path, $0.data) })
    }

    /// Validates a package so its publisher may be presented for explicit first-install approval.
    static func inspect(
        _ contents: [String: Data],
        studioVersion: String,
        host: EditorStudioExtensionPlatform,
        speechPublishers: Set<Data> = EditorSpeechExtension.reviewedPublishers
    ) throws -> Verified {
        let manifest = try decode(contents)
        return try verify(contents, keys: [manifest.publisherKey], studioVersion: studioVersion, host: host, speechPublishers: speechPublishers)
    }

    static func verify(
        _ contents: [String: Data],
        keys: [Data],
        studioVersion: String,
        host: EditorStudioExtensionPlatform? = nil,
        speechPublishers: Set<Data> = EditorSpeechExtension.reviewedPublishers
    ) throws -> Verified {
        let manifest = try decode(contents)
        guard keys.contains(manifest.publisherKey), let encoded = contents["manifest.json"], let signature = contents["manifest.sig"],
              signature.count == 64,
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: manifest.publisherKey),
              key.isValidSignature(signature, for: encoded),
              Set(contents.keys) == Set(manifest.files.keys).union(metadata),
              manifest.files.allSatisfy({ name, hash in
                  guard let data = contents[name], !data.isEmpty else {
                      return false
                  }
                  return digest(data) == hash
              }) else { throw EditorStudioExtensionError.invalidPackage }

        guard host == nil || manifest.platform == host,
              manifest.transport == "native",
              let minimum = versionParts(manifest.minimumStudioVersion), let installed = installedVersionParts(studioVersion),
              !installed.lexicographicallyPrecedes(minimum) else { throw EditorStudioExtensionError.incompatiblePackage }
        if manifest.protocolVersion == systemProtocolVersion {
            return try manifest.verifySystem(
                contents,
                speechPublishers: speechPublishers,
                studioVersion: EditorAdaScriptStudioHost.parseRelease(studioVersion)
            )
        }
        guard let executable = contents[manifest.worker], manifest.platform.recognizesExecutable(executable) else {
            throw EditorStudioExtensionError.invalidPackage
        }
        if manifest.isSpeech {
            return try EditorSpeechExtension.verify(manifest)
        }
        guard manifest.capability == "animation.generate", manifest.extensionID != EditorSpeechExtension.id,
              manifest.entryPoint.hasSuffix(".ada") else { throw EditorStudioExtensionError.incompatiblePackage }
        return try verifiedTool(manifest, contents: contents, studioVersion: EditorAdaScriptStudioHost.parseRelease(studioVersion))
    }

    private static func verifiedTool(_ manifest: Self, contents: [String: Data], studioVersion: AdaScriptVersion?) throws -> Verified {
        let inputs = try manifest.files.keys.filter { $0.hasSuffix(".ada") }.sorted().map { name in
            guard let data = contents[name], data.count <= 256 * 1024, let source = String(data: data, encoding: .utf8) else {
                throw EditorStudioExtensionError.invalidPackage
            }
            return AdaScriptCompilerSource(path: name, source: source)
        }
        guard let sources = try? EditorAdaScriptStudioHost.select(inputs, version: studioVersion),
              let schemas = try? AdaScriptSchemaParser.parseTools(sources: sources), schemas.count == 1,
              let schema = schemas.first, schema.id == manifest.extensionID, schema.sourcePath == manifest.entryPoint,
              schema.apiVersion == 2, schema.platforms.contains(manifest.platform.toolPlatform), schema.permissions.contains(.animationRead),
              Set(schema.permissions).isSubset(of: [.animationRead, .animationPreview, .animationWrite]) else {
            throw EditorStudioExtensionError.invalidPackage
        }
        let panels = manifest.files.keys.filter { $0.hasSuffix(".ui") }
        guard !panels.isEmpty, panels.allSatisfy({ name in
            guard let data = contents[name], data.count <= 512 * 1024, let source = String(data: data, encoding: .utf8) else {
                return false
            }
            return (try? UISceneDocument.decode(source)) != nil
        }) else { throw EditorStudioExtensionError.invalidPackage }
        return .init(manifest: manifest, schema: schema, sources: sources, studioVersion: studioVersion)
    }

    private static func decode(_ contents: [String: Data]) throws -> Self {
        guard let data = contents["manifest.json"], data.count <= 32 * 1024,
              let header = try? JSONDecoder().decode(Header.self, from: data) else { throw EditorStudioExtensionError.invalidPackage }
        guard [protocolVersion, systemProtocolVersion].contains(header.protocolVersion) else { throw EditorStudioExtensionError.incompatiblePackage }
        guard let manifest = try? JSONDecoder().decode(Self.self, from: data),
              validID(manifest.extensionID), versionParts(manifest.version) != nil,
              manifest.publisherKey.count == 32,
              manifest.files[manifest.worker] != nil,
              (manifest.system != nil) == (manifest.protocolVersion == systemProtocolVersion),
              manifest.system != nil || manifest.platform != .windowsX64 || manifest.worker.lowercased().hasSuffix(".exe"),
              manifest.files[manifest.entryPoint] != nil,
              (1...maximumFiles - metadata.count).contains(manifest.files.count), manifest.files.keys.allSatisfy(validFilename),
              Set(manifest.files.keys.map { $0.lowercased() }).count == manifest.files.count,
              Set(manifest.files.keys.map { $0.lowercased() }).isDisjoint(with: metadata)
        else { throw EditorStudioExtensionError.invalidPackage }
        return manifest
    }

    private struct Header: Decodable { let protocolVersion: Int }

    static func validID(_ value: String) -> Bool {
        (3...96).contains(value.utf8.count) && value.wholeMatch(of: /[a-z][a-z0-9-]*(\.[a-z][a-z0-9-]*)+/) != nil
    }

    private static func validFilename(_ value: String) -> Bool {
        guard (1...128).contains(value.utf8.count), value.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9_.-]*/) != nil,
              !value.hasSuffix("."), let base = value.split(separator: ".").first?.lowercased() else {
            return false
        }
        return !["con", "prn", "aux", "nul"].contains(base) && base.wholeMatch(of: /(com|lpt)[0-9]/) == nil
    }

    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    static func read(_ file: URL, limit: Int) throws -> Data {
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink == false, let size = values.fileSize, size > 0, size <= limit
        else { throw EditorStudioExtensionError.invalidPackage }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: limit + 1), data.count == size else { throw EditorStudioExtensionError.invalidPackage }
        return data
    }

    static func versionParts(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ $0.wholeMatch(of: /0|[1-9][0-9]{0,8}/) != nil }) else {
            return nil
        }
        return parts.compactMap { Int($0) }
    }

    private static func installedVersionParts(_ version: String) -> [Int]? {
        if version.hasPrefix("editor-v") {
            let parts = version.dropFirst(8).split(separator: "-", omittingEmptySubsequences: false)
            guard let first = parts.first, parts.count <= 2, parts.dropFirst().allSatisfy({ $0.wholeMatch(of: /[0-9]{8}/) != nil }) else {
                return nil
            }
            return versionParts(String(first))
        }
        return versionParts(version.hasPrefix("v") ? String(version.dropFirst()) : version)
    }
}

enum EditorStudioExtensionError: Equatable, LocalizedError, Sendable {
    case invalidPackage, incompatiblePackage, publisherChanged, invalidResult, invalidRequest
    case unavailable, workerUnavailable, workerFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidPackage: "The extension package failed verification. Download a new copy from the publisher."
        case .incompatiblePackage: "Install an extension package for this operating system and version of Ada Studio."
        case .publisherChanged: "The publisher does not match the installed extension."
        case .invalidResult: "The extension returned an invalid animation."
        case .invalidRequest: "The animation request exceeds the extension limits."
        case .unavailable: "The extension or its target is no longer available."
        case .workerUnavailable: "The native extension worker could not start. Reinstall the extension and retry."
        case .workerFailed: "The extension could not generate an animation. Check its setup and retry."
        }
    }
}
