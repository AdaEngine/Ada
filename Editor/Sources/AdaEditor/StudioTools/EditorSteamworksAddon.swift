import AdaScripting
import AdaStudioCore
import Foundation

enum EditorSteamworksAddon {
    static let id = "steamworks"
    static let nativeID = "adaengine.steamworks"
    static let nativeSDKPath = "bin/windows-x64/steam_api64.dll"
    static let nativeSDKFolderEnvironmentKey = "ADA_NATIVE_STEAM_SDK_FOLDER"
    static let nativeAppIDEnvironmentKey = "ADA_NATIVE_STEAM_APP_ID"
    static let manifestName = "runtime-addon.json"
    private static let members: Set<String> = [manifestName, "README.md", "LICENSE", "AchievementExample.ada"]
    private static let receiptName = "steamworks-addon.json"

    static var isSupported: Bool {
        #if os(Windows) && arch(x86_64)
        true
        #else
        false
        #endif
    }

    enum Failure: LocalizedError {
        case invalidPackage, platform, project, invalidReceipt, existingInstall, missingSDK, missingLibrary
        case preferenceWrite

        var errorDescription: String? {
            switch self {
            case .invalidPackage: "The Steamworks ZIP is invalid. Download it again from Ada Asset Store."
            case .platform: "Steamworks requires Ada Studio on Windows x64."
            case .project: "Open an AdaScript project to install Steamworks."
            case .invalidReceipt: "The Steamworks installation receipt is invalid. Check the project’s .ada folder."
            case .existingInstall: "The Steamworks ZIP must be a newer version from the same Store listing."
            case .missingSDK: "Choose your Steamworks SDK folder in Project Settings."
            case .missingLibrary: "The SDK folder must contain redistributable_bin/win64/steam_api64.dll."
            case .preferenceWrite: "Could not save the Steamworks SDK folder on this computer."
            }
        }
    }

    struct Receipt: Codable, Equatable, Sendable {
        let version: String
        let storeAsset: UUID?
    }

    private struct Manifest: Decodable {
        let schemaVersion: Int
        let id: String
        let version: String
    }

    static func permits(_ path: String) -> Bool { members.contains(path) }

    static func installed(in project: URL) throws -> Receipt? {
        let candidate = receiptLocation(in: project)
        let manager = FileManager.default
        guard manager.fileExists(atPath: candidate.path)
            || (try? manager.destinationOfSymbolicLink(atPath: candidate.path)) != nil else { return nil }
        let receipt = try receiptURL(in: project)
        do {
            let installed = try JSONDecoder().decode(Receipt.self, from: EditorStudioPluginManifest.readFile(receipt))
            guard versionParts(installed.version) != nil else { throw Failure.invalidReceipt }
            return installed
        } catch { throw Failure.invalidReceipt }
    }

    static func install(
        _ files: [StudioFile],
        in project: URL,
        requiresExisting: Bool,
        expectedVersion: String?,
        storeAsset: UUID?
    ) throws -> String {
        guard isSupported else { throw Failure.platform }
        guard Set(files.map(\.path)) == members,
              files.allSatisfy({ !$0.data.isEmpty && !$0.data.contains(0) && String(data: $0.data, encoding: .utf8) != nil }),
              let data = files.first(where: { $0.path == manifestName })?.data,
              let fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              Set(fields.keys) == ["schemaVersion", "id", "version"],
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              manifest.schemaVersion == 1, manifest.id == id, let version = versionParts(manifest.version),
              expectedVersion == nil || expectedVersion == manifest.version else { throw Failure.invalidPackage }
        let receipt = try receiptURL(in: project)
        return try EditorStudioPluginInstaller.withDirectoryLock(in: receipt.deletingLastPathComponent()) {
            var settings = try ProjectSystem.validateProjectLayout(at: project)
            guard settings.build.system == .adaScript else { throw Failure.project }
            let previous = try installed(in: project)
            guard !requiresExisting || previous != nil else { throw Failure.existingInstall }
            if let previous {
                guard storeAsset == nil || previous.storeAsset == nil || previous.storeAsset == storeAsset else {
                    throw Failure.existingInstall
                }
                if manifest.version == previous.version, storeAsset == nil || previous.storeAsset == storeAsset {
                    return id
                }
                guard let old = versionParts(previous.version),
                      manifest.version == previous.version || old.lexicographicallyPrecedes(version) else {
                    throw Failure.existingInstall
                }
            } else if settings.runtime.plugins.settings.steamworks.enabled {
                settings.runtime.plugins.settings.steamworks.enabled = false
                try ProjectSystem.saveProject(settings, at: project)
            }
            let record = Receipt(version: manifest.version, storeAsset: storeAsset ?? previous?.storeAsset)
            try JSONEncoder().encode(record).write(to: receipt, options: .atomic)
            return id
        }
    }

    static func uninstall(_ receipt: Receipt, in project: URL) throws {
        let location = try receiptURL(in: project)
        try EditorStudioPluginInstaller.withDirectoryLock(in: location.deletingLastPathComponent()) {
            guard try installed(in: project) == receipt else { throw Failure.invalidReceipt }
            var settings = try ProjectSystem.loadProject(at: project)
            if settings.runtime.plugins.settings.steamworks.enabled {
                settings.runtime.plugins.settings.steamworks.enabled = false
                try ProjectSystem.saveProject(settings, at: project)
            }
            try FileManager.default.removeItem(at: location)
        }
    }

    static func sdkFolder(in project: URL, defaults: UserDefaults = .standard) -> URL? {
        defaults.string(forKey: sdkPreferenceKey(for: project)).map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    static func rememberSDKFolder(_ folder: URL, in project: URL, defaults: UserDefaults = .standard) throws {
        let key = sdkPreferenceKey(for: project)
        let previous = defaults.string(forKey: key)
        defaults.set(folder.resolvingSymlinksInPath().standardizedFileURL.path, forKey: key)
        if !defaults.synchronize() {
            defaults.set(previous, forKey: key)
            throw Failure.preferenceWrite
        }
    }

    static func sdkLibrary(in project: URL) throws -> URL {
        guard let folder = sdkFolder(in: project) else { throw Failure.missingSDK }
        return try sdkLibrary(at: folder)
    }

    static func sdkLibrary(at folder: URL) throws -> URL {
        let library = try sdkLibraryLocation(at: folder)
        try AdaScriptSteamworksSession.validateLibrary(at: library)
        return library
    }

    static func sdkLibraryLocation(at folder: URL) throws -> URL {
        let library = folder.resolvingSymlinksInPath().standardizedFileURL
            .appendingPathComponent("redistributable_bin/win64/steam_api64.dll", isDirectory: false)
        guard FileManager.default.fileExists(atPath: library.path),
              library.resolvingSymlinksInPath().pathComponents == library.pathComponents else { throw Failure.missingLibrary }
        return library
    }

    private static func sdkPreferenceKey(for project: URL) -> String {
        let path = project.resolvingSymlinksInPath().standardizedFileURL.path
        #if os(Windows)
        return "AdaStudio.Steamworks.SDK." + path.lowercased()
        #else
        return "AdaStudio.Steamworks.SDK." + path
        #endif
    }

    private static func receiptLocation(in project: URL) -> URL {
        project.resolvingSymlinksInPath().standardizedFileURL
            .appendingPathComponent(ProjectSystem.metadataDirectoryName, isDirectory: true)
            .appendingPathComponent(receiptName, isDirectory: false)
    }

    private static func receiptURL(in project: URL) throws -> URL {
        let receipt = receiptLocation(in: project)
        let metadata = receipt.deletingLastPathComponent()
        let manager = FileManager.default
        guard metadata.resolvingSymlinksInPath().pathComponents == metadata.pathComponents,
              receipt.resolvingSymlinksInPath().pathComponents == receipt.pathComponents,
              (try? manager.destinationOfSymbolicLink(atPath: metadata.path)) == nil,
              (try? manager.destinationOfSymbolicLink(atPath: receipt.path)) == nil else {
            throw Failure.invalidReceipt
        }
        return receipt
    }

    private static func versionParts(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        let values = parts.compactMap { part -> Int? in
            guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }),
                  part.count == 1 || part.first != "0" else { return nil }
            return Int(part)
        }
        return parts.count == 3 && values.count == 3 ? values : nil
    }
}
