import Foundation

struct EditorStudioPluginManifest: Decodable, Sendable {
    static let filename = "plugin.json"
    static let sourceDirectory = "Sources"
    static let fileLimit = 64 * 1024

    enum ActionKind: String, Decodable, Sendable { case assetSearch, tool }
    enum SourceLayout: Hashable { case flat, sources }

    struct Action: Decodable, Sendable {
        let id: String
        let kind: ActionKind
        let title: LocalizedText
        let description: LocalizedText?
        let binding: String
        let effect: String
        let input: EditorCloudValue?
        let output: EditorCloudValue?
        let assetReferenceInput: String?
    }

    struct LocalizedText: Decodable, Sendable {
        let en: String
        let ru: String

        var isValidDescription: Bool {
            [en, ru].allSatisfy { text in
                text.utf8.count <= 480 && !text.trimmingCharacters(in: .whitespaces).isEmpty &&
                    !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            }
        }
    }

    let version: Int
    let id: String
    /// Retained for reading receipts of old native-view packages during upgrade.
    let view: String?
    let workbench: String?
    let actions: [Action]
    let changelog: String?
    let network: EditorStudioNetworkPolicy?
    let system: EditorSystemManifest?

    func supports(apiVersion: Int, permissions: Set<String>) -> Bool {
        switch apiVersion {
        case 1, 2: return version == 1 && !permissions.contains("network")
        case 3: return version == 2 && network == nil && !permissions.contains("network")
        case 4: return version == 2 && network != nil && permissions == ["network", "editor.plugins.library"]
        case 5: return version == 3 && system?.permissions == permissions
        default: return false
        }
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= fileLimit else { throw Failure.manifest }
        let manifest = try JSONDecoder().decode(Self.self, from: data)
        try manifest.validate()
        return manifest
    }

    static func readFile(_ url: URL, limit: Int = fileLimit) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, let size = values.fileSize, size <= limit else { throw Failure.manifest }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw Failure.manifest }
        return data
    }

    /// A managed ZIP accepts root-level legacy sources or a single Sources directory.
    static func sourceLayout(of path: String) -> SourceLayout? {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard let name = components.last, components.count == 1 || (components.count == 2 && components[0] == sourceDirectory) else {
            return nil
        }
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, ["ada", "ui"].contains(parts[1]),
              parts[0].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) else {
            return nil
        }
        let stem = parts[0].uppercased()
        let device = ["CON", "PRN", "AUX", "NUL"].contains(stem) ||
            (stem.count == 4 && (stem.hasPrefix("COM") || stem.hasPrefix("LPT")) && stem.last?.isNumber == true)
        if device {
            return nil
        }
        return components.count == 1 ? .flat : .sources
    }

    func validatePackagePaths(_ paths: [String]) throws {
        let sources = paths.filter { $0 != Self.filename }
        let layouts = sources.compactMap(Self.sourceLayout(of:))
        guard paths.contains(Self.filename), Set(paths.map { $0.lowercased() }).count == paths.count,
              sources.count == layouts.count, Set(layouts).count == 1,
              version >= 2 || layouts.first == .flat,
              workbench.map(paths.contains) != false else { throw Failure.archive }
        if let system {
            guard layouts.first == .sources, paths.contains(system.entry), paths.count <= 12,
                  system.kind != .panel || paths.contains(where: { $0.hasSuffix(".ui") }) else { throw Failure.archive }
        }
    }

    func workbenchURL(in directory: URL) throws -> URL? {
        guard let workbench else {
            return nil
        }
        let url = directory.appendingPathComponent(workbench).standardizedFileURL
        let parent = url.deletingLastPathComponent()
        guard parent.resolvingSymlinksInPath().standardizedFileURL.pathComponents == parent.pathComponents else {
            throw Failure.manifest
        }
        return url
    }

    private func validate() throws {
        guard [1, 2, 3].contains(version), (version == 3) == (system != nil), Self.acceptsID(id, punctuation: ".-"), actions.count <= 12,
              Set(actions.map(\.id)).count == actions.count, changelog.map({ $0.utf8.count <= 16_384 }) != false else {
            throw Failure.manifest
        }
        if let system {
            guard actions.isEmpty, workbench == nil, view == nil, network == nil else { throw Failure.manifest }
            try system.validate(signed: false)
        } else if version == 1 {
            guard workbench == nil, network == nil, view.map({ Self.acceptsID($0.lowercased(), punctuation: "-") }) != false else { throw Failure.manifest }
        } else {
            guard view == nil, let workbench, workbench.hasSuffix(".ui"),
                  workbench.utf8.count <= 72, Self.sourceLayout(of: workbench) != nil else {
                throw Failure.manifest
            }
        }
        for action in actions {
            guard Self.acceptsID(action.id, punctuation: "_"), Self.acceptsID(action.binding, punctuation: "_"),
                  action.effect == "read", [action.title.en, action.title.ru].allSatisfy({ !$0.isEmpty && $0.utf8.count <= 220 }),
                  action.description?.isValidDescription != false else {
                throw Failure.manifest
            }
            switch action.kind {
            case .assetSearch:
                guard action.input == nil, action.output == nil, action.assetReferenceInput == nil else { throw Failure.manifest }
            case .tool:
                guard let input = action.input, let output = action.output,
                      input["additionalProperties"].bool == false, output["additionalProperties"].bool == false else { throw Failure.manifest }
                _ = try EditorLocalMCPToolSchema(input)
                _ = try EditorLocalMCPToolSchema(output)
                if let key = action.assetReferenceInput {
                    guard input["properties"][key]["type"].string == "string",
                          input["required"].array.contains(.string(key)) else { throw Failure.manifest }
                }
            }
        }
    }

    private static func acceptsID(_ value: String, punctuation: String) -> Bool {
        let allowed = "abcdefghijklmnopqrstuvwxyz0123456789" + punctuation
        return value.count <= 64 && value.first.map { $0 >= "a" && $0 <= "z" } == true && value.allSatisfy { allowed.contains($0) }
    }

    enum Failure: LocalizedError {
        case manifest, archive, destination, platform, unavailable

        var errorDescription: String? {
            switch self {
            case .manifest: "The Studio plugin manifest is invalid or unsupported."
            case .archive: "The Studio plugin archive is invalid or unsupported."
            case .destination: "A different plugin is already installed in this location."
            case .platform: "This tool requires an unsupported Studio API or platform."
            case .unavailable: "The Studio plugin action is unavailable."
            }
        }
    }
}
