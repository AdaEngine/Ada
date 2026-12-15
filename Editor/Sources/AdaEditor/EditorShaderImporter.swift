#if os(Windows) || os(macOS) || os(Linux)
@_spi(AdaEngine) import AdaEngine
import Crypto
import Foundation

/// Runs the installed host compiler against private snapshots. Only an explicit save
/// or import may publish the returned bytes after checking the document revision.
enum EditorShaderImporter {
    enum Status: Equatable, Sendable {
        case unimported, ready, stale, failed
    }

    enum Failure: LocalizedError, Equatable {
        case invalidSource, stale, tooManyHelpers, missingHost, invalidArtifact
        case compiler(String)

        var errorDescription: String? {
            switch self {
            case .invalidSource:
                return "Choose a .wesl or .gdshader inside Assets, up to 64 KiB."
            case .stale:
                return "The shader or a helper changed. Reimport the current source."
            case .tooManyHelpers:
                return "Use a smaller shader package folder (up to 256 modules and 4 MiB)."
            case .missingHost:
                return "Install Python 3.9+ on PATH and set ADAENGINE_PACKAGE_PATH to the engine SDK and ADA_CANVAS_BAKER to the built AdaShaderGraphBaker."
            case .invalidArtifact:
                return "Shader validation failed. Reimport the source with the matching Studio tools."
            case .compiler(let diagnostic):
                return diagnostic
            }
        }
    }

    private struct Receipt: Decodable {
        let studioShaderDigest: String
    }

    private static let sourceLimit = 65_536
    private static let artifactLimit = 8 * 1_024 * 1_024

    @concurrent
    static func compile(source: URL, root: URL, text: String, camera: Bool) async throws -> Data {
        try Task.checkCancellation()
        guard text.utf8.count <= sourceLimit else { throw Failure.invalidSource }
        let source = try checked(source: source, root: root)
        let host = try tools(root: root)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let staged = folder.appendingPathComponent(source.lastPathComponent)
        let output = destination(staged, camera: camera)
        let digest = try snapshot(source: source, data: Data(text.utf8), camera: camera, into: folder)
        try Task.checkCancellation()

        // Isolated Python ignores PYTHONPATH, user site modules and the current project.
        let launch = "import sys; sys.path.insert(0,sys.argv.pop(1)); from script.ada_tools.cli import main; sys.exit(main())"
        let command = EditorProcessCommand(
            executablePath: host.python,
            arguments: [
                "-I", "-S", "-B", "-c", launch, host.engine.path,
                camera ? "camera-effect" : "import-canvas", staged.path, output.path, "--baker", host.baker
            ],
            workingDirectory: host.engine,
            displayName: "Import \(source.lastPathComponent)",
            captureLimit: 16_384,
            superviseProcessTree: true
        )
        let result = await EditorProcessRunner().run(command)
        try Task.checkCancellation()
        guard result.succeeded else {
            if result.exitCode == 127 { throw Failure.missingHost }
            let message = result.standardError.isEmpty ? result.standardOutput : result.standardError
            let diagnostic = message.replacingOccurrences(of: folder.path, with: source.deletingLastPathComponent().path)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw Failure.compiler(diagnostic.isEmpty ? "Cannot import \(source.lastPathComponent)." : diagnostic)
        }
        let bytes = try boundedRead(output, limit: artifactLimit)
        guard bytes.first == Character("{").asciiValue else { throw Failure.invalidArtifact }
        // Keep all original integer keys and floating point representations intact.
        var data = Data("{\"studioShaderDigest\":\"\(digest)\",".utf8)
        data.append(bytes.dropFirst())
        try validate(data, camera: camera)
        return data
    }

    static func publish(data: Data, source: URL, root: URL, camera: Bool) throws {
        let source = try checked(source: source, root: root)
        try validate(data, camera: camera)
        try requireCurrent(data, source: source, camera: camera)
        let output = destination(source, camera: camera)
        guard contains(output, in: root) else { throw Failure.invalidSource }
        try Task.checkCancellation()
        let previous = destination(source, camera: !camera)
        let manager = FileManager.default
        guard manager.fileExists(atPath: previous.path) else {
            try data.write(to: output, options: .atomic)
            return
        }
        // Only retire a Studio-owned artifact when switching a detached source.
        guard contains(previous, in: root), !manager.fileExists(atPath: output.path),
              try previous.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else { throw Failure.invalidArtifact }
        let old = try boundedRead(previous, limit: artifactLimit)
        _ = try JSONDecoder().decode(Receipt.self, from: old)
        try validate(old, camera: !camera)
        try data.write(to: output, options: .withoutOverwriting)
        do {
            try manager.removeItem(at: previous)
        } catch {
            if (try? boundedRead(output, limit: artifactLimit)) == data { try? manager.removeItem(at: output) }
            throw error
        }
    }

    static func status(source: URL, root: URL, camera: Bool) -> Status {
        do {
            let source = try checked(source: source, root: root)
            let output = destination(source, camera: camera)
            guard FileManager.default.fileExists(atPath: output.path) else {
                return .unimported
            }
            guard contains(output, in: root) else {
                return .failed
            }
            let data = try boundedRead(output, limit: artifactLimit)
            try validate(data, camera: camera)
            guard FileManager.default.fileExists(atPath: source.path) else {
                return .stale
            }
            return try isCurrent(data, source: source, camera: camera) ? .ready : .stale
        } catch {
            return .failed
        }
    }

    private static func validate(_ data: Data, camera: Bool) throws {
        guard data.count <= artifactLimit else { throw Failure.invalidArtifact }
        if camera {
            _ = try CameraPostEffect(data: data)
        } else {
            _ = try ImportedCanvasMaterial(data: data)
        }
    }

    static func requireCurrent(_ data: Data, source: URL, camera: Bool) throws {
        guard try isCurrent(data, source: source, camera: camera) else { throw Failure.stale }
    }

    private static func isCurrent(_ data: Data, source: URL, camera: Bool) throws -> Bool {
        let receipt = try JSONDecoder().decode(Receipt.self, from: data)
        let bytes = try boundedRead(source, limit: sourceLimit)
        return try receipt.studioShaderDigest == snapshot(source: source, data: bytes, camera: camera, into: nil)
    }

    private static func destination(_ source: URL, camera: Bool) -> URL {
        source.appendingPathExtension(camera ? "cameraeffect" : "canvasmaterial")
    }

    private static func contains(_ url: URL, in root: URL) -> Bool {
        let folder = root.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        // Windows only expands short names for existing paths. Resolve the parent
        // first so a new output under a short TEMP path has the same root identity.
        let normalized = url.standardizedFileURL
        let path = normalized.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(normalized.lastPathComponent).resolvingSymlinksInPath().pathComponents
        return path.count > folder.count && path.starts(with: folder)
    }

    private static func checked(source: URL, root: URL) throws -> URL {
        guard root.isFileURL, source.isFileURL, contains(source, in: root),
              ["wesl", "gdshader"].contains(source.pathExtension) else { throw Failure.invalidSource }
        return source.standardizedFileURL
    }

    static func boundedRead(_ url: URL, limit: Int) throws -> Data {
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw Failure.invalidSource }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw Failure.invalidSource }
        return data
    }

    /// The WESL linker resolves package:: paths relative to the source directory.
    /// Snapshot a bounded package so an unsaved entry can use helpers without modifying the project.
    private static func snapshot(source: URL, data: Data, camera: Bool, into folder: URL?) throws -> String {
        var hash = SHA256()
        hash.update(data: Data([camera ? 1 : 0]))
        let base = source.deletingLastPathComponent()
        var files = [source]
        if source.pathExtension == "wesl", data.range(of: Data("::".utf8)) != nil {
            files += try helperFiles(under: base, excluding: source)
        }
        var remaining = 4 * 1_024 * 1_024
        for file in files {
            try Task.checkCancellation()
            let path = file.pathComponents.dropFirst(base.pathComponents.count).joined(separator: "/")
            let bytes = file == source ? data : try boundedRead(file, limit: sourceLimit)
            remaining -= bytes.count
            guard remaining >= 0 else { throw Failure.tooManyHelpers }
            hash.update(data: Data(path.utf8))
            hash.update(data: Data([0]))
            hash.update(data: Data(SHA256.hash(data: bytes)))
            if let folder {
                let staged = folder.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: staged.deletingLastPathComponent(), withIntermediateDirectories: true)
                try bytes.write(to: staged, options: .withoutOverwriting)
            }
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func helperFiles(under base: URL, excluding source: URL) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
        guard let enumerator = FileManager.default.enumerator(
            at: base, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { throw Failure.invalidSource }
        var helpers: [URL] = []
        for case let file as URL in enumerator {
            try Task.checkCancellation()
            let info = try file.resourceValues(forKeys: keys)
            guard info.isDirectory == true || file.pathExtension == "wesl" else { continue }
            if info.isSymbolicLink == true || !contains(file, in: base) {
                if info.isDirectory == true { enumerator.skipDescendants() }
                continue
            }
            guard info.isRegularFile == true, file.pathExtension == "wesl", file.path != source.path else { continue }
            helpers.append(file)
            guard helpers.count < 256 else { throw Failure.tooManyHelpers }
        }
        return helpers.sorted { $0.path < $1.path }
    }

    private static func tools(root: URL) throws -> (python: String, engine: URL, baker: String) {
        let manager = FileManager.default
        let project = root.deletingLastPathComponent()
        guard let engine = EditorEngineSource.locate(), !contains(engine.appendingPathComponent("script/ada_tools/cli.py"), in: project),
              manager.fileExists(atPath: engine.appendingPathComponent("script/ada_tools/cli.py").path) else { throw Failure.missingHost }
        func trusted(_ path: String) -> Bool {
            let url = URL(fileURLWithPath: path)
            return EditorHostTools.isAbsolutePath(path) && !contains(url, in: project) && manager.isExecutableFile(atPath: path)
        }
        #if os(Windows)
        let name = "AdaShaderGraphBaker.exe"
        let interpreters = [EditorHostTools.executable("python"), EditorHostTools.executable("python3")]
        #else
        let name = "AdaShaderGraphBaker"
        let interpreters = [EditorHostTools.executable("python3"), "/usr/bin/python3", "/opt/homebrew/bin/python3", "/usr/local/bin/python3"]
        #endif
        var candidates = [String]()
        if let configured = EditorHostTools.environmentValue("ADA_CANVAS_BAKER") {
            candidates.append(configured)
        } else {
            for directory in ["bin", ".build/debug", ".build/release"] {
                candidates.append(engine.appendingPathComponent(directory).appendingPathComponent(name).path)
            }
        }
        guard let python = interpreters.first(where: trusted),
              let baker = candidates.first(where: trusted) else { throw Failure.missingHost }
        return (python, engine, baker)
    }
}
#endif
