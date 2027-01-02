import AdaEngine
import AdaScriptCompilerCore
import AdaScripting
import Foundation

extension EditorStudioExtensionManifest {
    /// This path compiles the restricted entry and validates declarative UI only.
    /// Neither the verified worker nor any tool initializer runs during inspection.
    func verifySystem(_ contents: [String: Data], speechPublishers: Set<Data>, studioVersion: AdaScriptVersion?) throws -> Verified {
        let invalid = EditorStudioExtensionError.invalidPackage
        guard let system, entryPoint == system.entry, entryPoint.hasSuffix(".ada"),
              capability == (system.kind == .speech ? EditorSpeechExtension.capability : "studio.system"),
              isSpeech || extensionID != EditorSpeechExtension.id,
              !isSpeech || speechPublishers.contains(publisherKey) else { throw invalid }
        do { try system.validate(signed: true) } catch { throw invalid }
        let programs = (system.programs ?? []).compactMap(\.file)
        let libraries = (system.modules ?? []).map(\.library)
        let dependencies = (system.modules ?? []).flatMap(\.dependencies)
        let code = Set(programs + libraries + dependencies)
        guard programs.contains(worker) || libraries.contains(worker),
              Set(programs).isDisjoint(with: libraries + dependencies),
              code.isSubset(of: files.keys) else { throw invalid }
        for file in programs {
            guard platform != .windowsX64 || file.lowercased().hasSuffix(".exe"),
                  let bytes = contents[file], platform.recognizesExecutable(bytes) else { throw invalid }
        }
        for file in libraries + dependencies {
            guard let data = contents[file], platform.recognizesLibrary(file, data: data) else { throw invalid }
        }

        let panels = files.keys.filter { $0.hasSuffix(".ui") }
        guard panels.isEmpty == (system.kind != .panel) else { throw invalid }
        for file in files.keys where !code.contains(file) {
            guard let data = contents[file], !platform.recognizesExecutable(data), !platform.recognizesLibrary(file, data: data),
                  !["dll", "exe", "so", "dylib", "bat", "cmd", "com"].contains(URL(fileURLWithPath: file).pathExtension.lowercased()) else { throw invalid }
            if file.hasSuffix(".ui") {
                guard data.count <= 512 * 1_024, let source = String(data: data, encoding: .utf8),
                      (try? UISceneDocument.decode(source)) != nil else { throw invalid }
            }
        }
        let inputs = try files.keys.filter { $0.hasSuffix(".ada") }.sorted().map { name in
            guard let data = contents[name], data.count <= 256 * 1_024, let source = String(data: data, encoding: .utf8) else { throw invalid }
            return AdaScriptCompilerSource(path: name, source: source)
        }
        guard let sources = try? EditorAdaScriptStudioHost.select(inputs, version: studioVersion),
              let schemas = try? AdaScriptSchemaParser.parseTools(sources: sources), schemas.count == 1,
              let schema = schemas.first, schema.id == extensionID, schema.version == version,
              Set(schema.platforms).isSubset(of: [.windows, .linux]), schema.platforms.contains(platform.toolPlatform),
              system.speech.map({ $0.name == schema.name }) != false,
              system.kind == .panel || schema.placement == nil else { throw invalid }
        do {
            try system.inspect(sources, schema: schema, studioVersion: studioVersion)
            try AdaScriptToolRuntime.inspectSystemTool(sources: sources, schema: schema, studioVersion: studioVersion)
        } catch { throw invalid }
        return .init(manifest: self, schema: schema, sources: sources, studioVersion: studioVersion)
    }
}

extension EditorStudioExtensionPlatform {
    func recognizesLibrary(_ file: String, data: Data) -> Bool {
        guard data.count >= 64 else {
            return false
        }
        let bytes = Array(data.prefix(64))
        switch self {
        case .linuxX64:
            return (file.hasSuffix(".so") || file.contains(".so.")) && bytes[16] == 3 && recognizesExecutable(data)
        case .windowsX64:
            let offset = Int(bytes[60]) | Int(bytes[61]) << 8 | Int(bytes[62]) << 16 | Int(bytes[63]) << 24
            guard file.lowercased().hasSuffix(".dll"), bytes.starts(with: [0x4d, 0x5a]), offset >= 64, offset <= data.count - 26 else {
                return false
            }
            let start = data.startIndex + offset
            let pe = Array(data[start..<(start + 26)])
            return pe.starts(with: [0x50, 0x45, 0, 0, 0x64, 0x86]) &&
                pe[22] & 2 != 0 && pe[23] & 0x20 != 0 && pe[24] == 0x0b && pe[25] == 2
        }
    }
}
