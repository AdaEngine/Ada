#if os(macOS) || os(Windows) || os(Linux)
import AdaScriptCompilerCore
import Foundation

/// A source SDK bundled with standalone Studio; host compilers remain external.
struct EditorBuildSDK: Sendable {
    let engineRoot: URL
    let compilerRoot: URL
    var engineVersion: AdaScriptVersion? = .engineRelease

    static func appBundle(containing executable: URL) -> URL? {
        let bin = executable.resolvingSymlinksInPath().deletingLastPathComponent()
        let contents = bin.deletingLastPathComponent()
        let app = contents.deletingLastPathComponent()
        guard bin.lastPathComponent == "MacOS", contents.lastPathComponent == "Contents", app.pathExtension == "app" else {
            return nil
        }
        return app
    }

    static func locate(
        override: String? = nil,
        executable: URL = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0]),
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> Self {
        if let explicit = override ?? environment["ADA_STUDIO_SDK"] {
            return try load(at: URL(fileURLWithPath: explicit))
        }
        #if os(Windows) || os(Linux)
        let installed = executable.deletingLastPathComponent().appendingPathComponent("BuildSDK")
        if FileManager.default.fileExists(atPath: installed.path) {
            return try load(at: installed)
        }
        #endif
        if let bundle = appBundle(containing: executable) {
            return try load(at: bundle.appendingPathComponent("Contents/Resources/BuildSDK"))
        }
        guard let engine = EditorEngineSource.locate(executable: executable, environment: environment) else {
            throw EditorCLIError.environment("AdaScript build SDK not found. Use --sdk or ADA_STUDIO_SDK.")
        }
        let candidates = environment["ADAENGINE_GRAVITY_PACKAGE_PATH"].map { [URL(fileURLWithPath: $0)] } ?? [
            engine.appendingPathComponent("Sources/gravity-lang"),
            engine.appendingPathComponent("Editor/.build/checkouts/gravity-lang"),
            engine.appendingPathComponent(".build/checkouts/gravity-lang"),
            engine.deletingLastPathComponent().appendingPathComponent("gravity-lang-aot"),
        ]
        guard let compiler = candidates.first(where: { FileManager.default.fileExists(atPath: $0.appendingPathComponent("tools/aot_build.py").path) }) else {
            throw EditorCLIError.environment("AdaScript build SDK not found. Use --sdk or ADA_STUDIO_SDK.")
        }
        let sdk = Self(engineRoot: engine, compilerRoot: compiler, engineVersion: release(at: engine))
        try sdk.validate()
        return sdk
    }

    /// A source override may point at a different checkout from the engine running Studio.
    static func release(at engineRoot: URL) -> AdaScriptVersion? {
        let directory = engineRoot.deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: directory.appendingPathComponent("sdk.json").path) {
            return (try? load(at: directory))?.engineVersion
        }
        let file = engineRoot.appendingPathComponent("Sources/AdaScriptCompilerCore/AdaScriptConditions.swift")
        guard let source = try? String(contentsOf: file, encoding: .utf8) else {
            return nil
        }
        let prefix = "public static let engineRelease = Self("
        let matches = source.split(whereSeparator: \.isNewline).map {
            $0.trimmingCharacters(in: .whitespaces)
        }.filter {
            $0.hasPrefix(prefix) && $0.hasSuffix(")")
        }
        guard matches.count == 1, let declaration = matches.first else {
            return nil
        }
        let fields = declaration.dropFirst(prefix.count).dropLast().split(separator: ",", omittingEmptySubsequences: false)
        guard fields.count == 3 else {
            return nil
        }
        return AdaScriptVersion(fields.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "."))
    }

    static func load(at directory: URL) throws -> Self {
        struct Manifest: Decodable {
            let schemaVersion: Int
            let engineVersion: String?
        }
        let manifestURL = directory.appendingPathComponent("sdk.json")
        guard let data = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data), manifest.schemaVersion == 1 else {
            throw EditorCLIError.environment("Build SDK manifest is missing or unsupported: \(manifestURL.path)")
        }
        let sdk = Self(
            engineRoot: directory.appendingPathComponent("AdaEngine"),
            compilerRoot: directory.appendingPathComponent("AdaScript"),
            engineVersion: manifest.engineVersion.flatMap(AdaScriptVersion.init)
        )
        try sdk.validate()
        return sdk
    }

    func validate() throws {
        for url in [engineRoot.appendingPathComponent("Package.swift"), compilerRoot.appendingPathComponent("Package.swift"), compilerRoot.appendingPathComponent("tools/aot_build.py")] {
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw EditorCLIError.environment("Incomplete build SDK: \(url.path)")
            }
        }
        // A packaged SDK is read-only; it must contain the already-built compiler.
        #if os(Windows)
        let compilerName = "gravity.exe"
        #else
        let compilerName = "gravity"
        #endif
        guard FileManager.default.isExecutableFile(atPath: compilerRoot.appendingPathComponent(compilerName).path) else {
            throw EditorCLIError.environment("AdaScript compiler is missing. Rebuild the standalone Studio SDK.")
        }
    }
}
#endif
