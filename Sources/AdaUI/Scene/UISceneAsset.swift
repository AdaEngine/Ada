import AdaAssets
import AdaRender
import AdaText
import AdaUIDescription
import AdaUtils
import Foundation

/// A reusable, VM-independent UI resource.
public struct UISceneAsset: Asset {
    public var document: UISceneDocument
    public var assetMetaInfo: AssetMetaInfo?

    public init(document: UISceneDocument) throws {
        try document.validate()
        self.document = document
    }
    public init(from assetDecoder: any AssetDecoder) throws {
        document = try UISceneDocument.decode(String(bytes: assetDecoder.assetData, encoding: .utf8) ?? "")
    }
    public func encodeContents(with assetEncoder: any AssetEncoder) throws { try assetEncoder.encode(document) }
    public static func extensions() -> [String] { ["ui"] }
}

/// Resolves relative resources and caches parsed documents for one runtime session.
@MainActor
public final class UISceneResources {
    public let rootURL: URL
    private let verifiedFiles: [String: Data]?
    private var images: [URL: Image] = [:]
    private var fonts: [URL: Font] = [:]
    private var documents: [URL: UISceneDocument] = [:]
    public private(set) var dependencies: Set<URL> = []

    /// When provided, verified files are the only source of resource bytes for this session.
    public init(rootURL: URL, verifiedFiles: [String: Data]? = nil) {
        self.rootURL = rootURL.resolvingSymlinksInPath().standardizedFileURL
        self.verifiedFiles = verifiedFiles
    }

    public func resolve(_ path: String, relativeTo source: URL? = nil) throws -> URL {
        let url: URL
        if path.hasPrefix("@res://") {
            url = rootURL.appendingPathComponent(String(path.dropFirst(7)))
        } else if path.hasPrefix("res://") {
            url = rootURL.appendingPathComponent(String(path.dropFirst(6)))
        } else if path.hasPrefix("/") {
            url = URL(fileURLWithPath: path)
        } else {
            url = (source?.deletingLastPathComponent() ?? rootURL).appendingPathComponent(path)
        }
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        guard resolved.path.hasPrefix(rootURL.path + "/") else {
            throw UIDiagnostic("UI resource is outside resource root: \(path)")
        }
        return resolved
    }

    public func image(_ path: String, relativeTo source: URL? = nil) throws -> Image {
        let url = try resolve(path, relativeTo: source)
        dependencies.insert(url)
        if let image = images[url] {
            return image
        }
        let image: Image
        if let data = try verifiedBytes(at: url) {
            image = try Image.decode(from: data, fileExtension: url.pathExtension)
        } else {
            image = try Image(contentsOf: url)
        }
        images[url] = image
        return image
    }

    public func font(_ path: String, size: Double, relativeTo source: URL? = nil) throws -> Font {
        let url = try resolve(path, relativeTo: source)
        guard verifiedFiles == nil, ["ttf", "otf"].contains(url.pathExtension.lowercased()),
            size.isFinite, size > 0, size <= 512 else { throw UIDiagnostic("Unsupported project font or size") }
        dependencies.insert(url)
        guard unsafe RenderEngine.shared != nil else { throw UIDiagnostic("Project fonts require an initialized render device") }
        guard var font = fonts[url] ?? Font.dynamic(fontPath: url, size: size) else {
            throw UIDiagnostic("Unable to load project font '\(path)'")
        }
        fonts[url] = font
        font.pointSize = size
        return font
    }

    public func load(_ url: URL) throws -> UISceneDocument {
        dependencies.insert(url)
        if let document = documents[url] {
            return document
        }
        let source: String
        if let data = try verifiedBytes(at: url) {
            guard let text = String(data: data, encoding: .utf8) else { throw UIDiagnostic("Invalid signed UI text.") }
            source = text
        } else {
            source = try String(contentsOf: url, encoding: .utf8)
        }
        let document = try UISceneDocument.decode(source)
        documents[url] = document
        return document
    }

    private func verifiedBytes(at url: URL) throws -> Data? {
        guard let verifiedFiles else {
            return nil
        }
        guard url.path.hasPrefix(rootURL.path + "/"), let bytes = verifiedFiles[String(url.path.dropFirst(rootURL.path.count + 1))] else {
            throw UIDiagnostic("The UI resource is outside the verified files.")
        }
        return bytes
    }

    /// Publishes validated content from an unsaved editor document.
    public func publish(_ document: UISceneDocument, at url: URL) throws {
        guard verifiedFiles == nil else { throw UIDiagnostic("Verified UI resources cannot be replaced by editor changes.") }
        try document.validate()
        documents[url.resolvingSymlinksInPath().standardizedFileURL] = document
    }

    public func invalidate(_ url: URL) {
        let url = url.resolvingSymlinksInPath().standardizedFileURL
        documents.removeValue(forKey: url)
        images.removeValue(forKey: url)
        fonts.removeValue(forKey: url)
    }
}

/// A file watcher or authoring tool publishes changes through the normal AdaUI event manager.
public struct UISceneResourceChanged: Event {
    public let url: URL
    public let document: UISceneDocument?
    public init(url: URL, document: UISceneDocument? = nil) {
        self.url = url
        self.document = document
    }
}
