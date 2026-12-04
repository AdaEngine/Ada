import AdaScriptCompilerCore
import AdaStudioCore
import Crypto
import Foundation

struct EditorStudioExtensionManifest: Decodable, Equatable, Sendable {
    struct Localized: Decodable, Equatable, Sendable {
        let en: String
        let ru: String

        func value(russian: Bool) -> String { russian ? ru : en }

        func isValid(upTo bytes: Int) -> Bool {
            [en, ru].allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf8.count <= bytes }
        }
    }

    struct Panel: Decodable, Equatable, Sendable {
        struct Duration: Decodable, Equatable, Sendable {
            let minimum: Double
            let maximum: Double
            let initial: Double

            static let standard = Self(minimum: 1, maximum: 10, initial: 4)

            var isValid: Bool {
                minimum.isFinite && maximum.isFinite && initial.isFinite
                    && minimum >= 0.1 && maximum <= 120 && minimum < maximum && (minimum...maximum).contains(initial)
            }
        }

        let title: Localized
        let clipName: Localized
        let descriptionLabel: Localized?
        let descriptionPlaceholder: Localized?
        let duration: Duration?
        let messages: [String: Localized]?

        var isValid: Bool {
            title.isValid(upTo: 96) && clipName.isValid(upTo: 128) && descriptionLabel?.isValid(upTo: 96) != false
                && descriptionPlaceholder?.isValid(upTo: 512) != false && duration?.isValid != false
                && (messages?.count ?? 0) <= 24
                && messages?.allSatisfy { (1...48).contains($0.key.utf8.count) && $0.value.isValid(upTo: 512) } != false
        }
    }

    static let protocolVersion = 2
    static let maximumBytes = 128 * 1024 * 1024
    static let maximumFiles = 64
    static let metadata: Set<String> = ["manifest.json", "manifest.sig"]

    let extensionID: String
    let version: String
    let minimumStudioVersion: String
    let platform: String
    let protocolVersion: Int
    let worker: String
    let distribution: String
    let capability: String
    let publisherKey: Data
    let files: [String: String]
    let panel: Panel
    let placement: AdaScriptToolPlacement?
    let icon: String?
    let context: AdaScriptToolContext?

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
    static func inspect(_ contents: [String: Data], studioVersion: String) throws -> Self {
        let manifest = try decode(contents)
        return try verify(contents, keys: [manifest.publisherKey], studioVersion: studioVersion)
    }

    static func verify(_ contents: [String: Data], keys: [Data], studioVersion: String) throws -> Self {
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

        guard manifest.platform == "windows-x64", manifest.protocolVersion == protocolVersion,
              manifest.capability == "animation.generate",
              let minimum = versionParts(manifest.minimumStudioVersion), let installed = installedVersionParts(studioVersion),
              !installed.lexicographicallyPrecedes(minimum) else { throw EditorStudioExtensionError.incompatiblePackage }
        return manifest
    }

    private static func decode(_ contents: [String: Data]) throws -> Self {
        guard let data = contents["manifest.json"], data.count <= 32 * 1024,
              let manifest = try? JSONDecoder().decode(Self.self, from: data),
              validID(manifest.extensionID), versionParts(manifest.version) != nil,
              (1...48).contains(manifest.distribution.utf8.count),
              manifest.distribution.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9_.-]*/) != nil,
              manifest.publisherKey.count == 32, manifest.panel.isValid,
              manifest.worker.hasSuffix(".sh"), manifest.files[manifest.worker] != nil,
              (1...maximumFiles - metadata.count).contains(manifest.files.count), manifest.files.keys.allSatisfy(validFilename),
              Set(manifest.files.keys.map { $0.lowercased() }).count == manifest.files.count,
              Set(manifest.files.keys.map { $0.lowercased() }).isDisjoint(with: metadata)
        else { throw EditorStudioExtensionError.invalidPackage }
        return manifest
    }

    static func validID(_ value: String) -> Bool {
        (3...96).contains(value.utf8.count) && value.wholeMatch(of: /[a-z][a-z0-9-]*(\.[a-z][a-z0-9-]*)+/) != nil
    }

    private static func validFilename(_ value: String) -> Bool {
        guard (1...128).contains(value.utf8.count), value.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9_.-]*/) != nil,
              !value.hasSuffix("."), let base = value.split(separator: ".").first?.lowercased() else { return false }
        return !["con", "prn", "aux", "nul"].contains(base) && base.wholeMatch(of: /(com|lpt)[0-9]/) == nil
    }

    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    static func read(_ file: URL, limit: Int) throws -> Data {
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink == false, let size = values.fileSize, (1...limit).contains(size)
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
        case .incompatiblePackage: "The extension package requires a compatible release of Ada Studio."
        case .publisherChanged: "The publisher does not match the installed extension."
        case .invalidResult: "The extension returned an invalid animation."
        case .invalidRequest: "The animation request exceeds the extension limits."
        case .unavailable: "The extension or its target is no longer available."
        case .workerUnavailable: "Check that the extension's WSL distribution is installed and retry."
        case .workerFailed: "The extension could not generate an animation. Check its setup and retry."
        }
    }
}
