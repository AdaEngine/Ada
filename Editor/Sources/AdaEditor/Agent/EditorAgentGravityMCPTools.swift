import AdaScriptCompilerCore
import Foundation
import MCP

@MainActor
final class EditorAgentGravityMCPTools {
    static let shared = EditorAgentGravityMCPTools()

    let drafts = EditorAgentScriptDraft()

    private init() {}

    static func tools() -> [Tool] {
        let text: Value = .object(["type": "string"])
        let file = objectSchema(properties: ["path": text, "content": text], required: ["path", "content"])
        let position = objectSchema(
            properties: [
                "path": pathProperty(), "line": .object(["type": "integer"]),
                "character": .object(["type": "integer", "description": "Zero-based UTF-16 code-unit offset, as used by LSP."]),
            ],
            required: ["line", "character"]
        )
        return [
            Tool(
                name: "editor.adascript.context",
                description: "Before the first AdaScript patch, get project prerequisites, a revision and an optional symbol (Health.current or a function). Read only.",
                inputSchema: objectSchema(properties: [
                    "symbol": text, "conditions": text,
                    "examples": .object(["type": "array", "items": objectSchema(properties: ["input": text, "expected": text], required: ["input", "expected"])]),
                ]),
                annotations: .init(readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
            ),
            Tool(
                name: "editor.adascript.check",
                description: "Check complete proposed .ada files in memory against a context revision. Use relative paths. Zero-based UTF-16. Build separately.",
                inputSchema: objectSchema(
                    properties: ["revision": text, "files": .object(["type": "array", "items": file])],
                    required: ["revision", "files"]
                ),
                annotations: .init(readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
            ),
            Tool(
                name: "editor.gravity.diagnostics",
                description: "Analyze and lint open or saved .ada/.gravity files. Fix lint warnings and compiler errors. Zero-based UTF-16 positions.",
                inputSchema: objectSchema(properties: ["path": pathProperty()]),
                annotations: .init(readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
            ),
            Tool(
                name: "editor.gravity.completion",
                description: "Get Gravity LSP completion items at a zero-based UTF-16 position in an .ada/.gravity file.",
                inputSchema: position,
                annotations: .init(readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
            ),
            Tool(
                name: "editor.gravity.hover",
                description: "Get Gravity LSP hover documentation at a zero-based UTF-16 position in an .ada/.gravity file.",
                inputSchema: position,
                annotations: .init(readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
            ),
            Tool(
                name: "editor.gravity.definition",
                description: "Resolve a Gravity LSP definition at a zero-based UTF-16 position. Returns the target file and LSP ranges.",
                inputSchema: position,
                annotations: .init(readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
            )
        ]
    }

    func handle(name: String, arguments: [String: Value]) async -> CallTool.Result? {
        do {
            let payload: String
            switch name {
            case "editor.adascript.context": payload = try await drafts.run(arguments, checking: false)
            case "editor.adascript.check": payload = try await drafts.run(arguments, checking: true)
            case "editor.gravity.diagnostics": payload = try await diagnostics(path: arguments["path"]?.stringValue)
            case "editor.gravity.completion": payload = try await completions(path: arguments["path"]?.stringValue, arguments: arguments)
            case "editor.gravity.hover": payload = try await hover(path: arguments["path"]?.stringValue, arguments: arguments)
            case "editor.gravity.definition": payload = try await definition(path: arguments["path"]?.stringValue, arguments: arguments)
            default: return nil
            }
            return .init(content: [.text(text: payload, annotations: nil, _meta: nil)], isError: false)
        } catch {
            return .init(content: [.text(text: error.localizedDescription, annotations: nil, _meta: nil)], isError: true)
        }
    }

    private func diagnostics(path: String?) async throws -> String {
        let (viewModel, fileURL, text) = try source(path: path)
        await viewModel.workspaceService.configureSourceWorkspace(projectURL: try requireProjectURL(viewModel))
        let analysis = await viewModel.workspaceService.adaScriptAnalysis(fileURL: fileURL, text: text)
        let results = analysis.diagnostics.map { diagnostic in
            [
                "path": diagnostic.filePath,
                "severity": diagnostic.severity.rawValue,
                "message": diagnostic.message,
                "source": diagnostic.source,
                "code": diagnostic.code as Any? ?? NSNull(),
                "range": lspRange(diagnostic.range, text: text)
            ] as [String: Any]
        }
        return try json(["path": relativePath(fileURL, projectURL: try requireProjectURL(viewModel)), "diagnostics": results])
    }

    private func completions(path: String?, arguments: [String: Value]) async throws -> String {
        let (viewModel, fileURL, text) = try source(path: path)
        let position = try sourcePosition(arguments: arguments, text: text)
        await viewModel.workspaceService.configureSourceWorkspace(projectURL: try requireProjectURL(viewModel))
        let items = await viewModel.workspaceService.completions(fileURL: fileURL, language: .ada, text: text, position: position)
        return try json([
            "path": relativePath(fileURL, projectURL: try requireProjectURL(viewModel)),
            "items": items.map { item in
                [
                    "label": item.label,
                    "detail": item.detail as Any? ?? NSNull(),
                    "insertText": item.insertText,
                    "kind": String(describing: item.kind),
                    "sortText": item.sortText as Any? ?? NSNull(),
                    "replacementRange": item.replacementRange.map { lspRange($0, text: text) } as Any? ?? NSNull()
                ] as [String: Any]
            }
        ])
    }

    private func hover(path: String?, arguments: [String: Value]) async throws -> String {
        let (viewModel, fileURL, text) = try source(path: path)
        let position = try sourcePosition(arguments: arguments, text: text)
        await viewModel.workspaceService.configureSourceWorkspace(projectURL: try requireProjectURL(viewModel))
        let value = await viewModel.workspaceService.hover(fileURL: fileURL, language: .ada, text: text, position: position)
        return try json([
            "path": relativePath(fileURL, projectURL: try requireProjectURL(viewModel)),
            "contents": value?.contents as Any? ?? NSNull(),
            "range": value?.range.map { lspRange($0, text: text) } as Any? ?? NSNull()
        ])
    }

    private func definition(path: String?, arguments: [String: Value]) async throws -> String {
        let (viewModel, fileURL, text) = try source(path: path)
        let position = try sourcePosition(arguments: arguments, text: text)
        await viewModel.workspaceService.configureSourceWorkspace(projectURL: try requireProjectURL(viewModel))
        let targets = await viewModel.workspaceService.definition(fileURL: fileURL, language: .ada, text: text, position: position)
        return try json([
            "path": relativePath(fileURL, projectURL: try requireProjectURL(viewModel)),
            "targets": targets.map { target in
                [
                    "path": target.filePath,
                    "uri": target.uri,
                    "range": lspRange(target.range, text: target.content ?? ""),
                    "selectionRange": lspRange(target.selectionRange, text: target.content ?? ""),
                    "documentation": target.documentation as Any? ?? NSNull()
                ] as [String: Any]
            }
        ])
    }

    private func source(path: String?) throws -> (EditorViewModel, URL, String) {
        guard
            let viewModel = EditorAgentMCPTools.shared.activeViewModel,
            let projectURL = viewModel.projectURL
        else {
            throw EditorGravityMCPError.noOpenProject
        }

        let relative: String
        if let path, !path.isEmpty {
            relative = path
        } else if case let .text(document)? = viewModel.workbench.activeDocument,
                  document.language == .ada {
            relative = document.relativePath
        } else {
            throw EditorGravityMCPError.noActiveGravityDocument
        }

        guard !relative.hasPrefix("/"), ["ada", "gravity"].contains(URL(fileURLWithPath: relative).pathExtension.lowercased()) else {
            throw EditorGravityMCPError.invalidSourcePath(relative)
        }
        let projectPath = projectURL.resolvingSymlinksInPath().standardizedFileURL.path
        let candidate = projectURL.appendingPathComponent(relative).standardizedFileURL
        let resolvedPath = candidate.resolvingSymlinksInPath().standardizedFileURL.path
        guard resolvedPath.hasPrefix(projectPath + "/") else {
            throw EditorGravityMCPError.invalidSourcePath(relative)
        }

        if let document = viewModel.workbench.openDocuments.compactMap({ document -> EditorTextDocument? in
            if case let .text(text) = document, text.relativePath == relative, text.language == .ada {
                return text
            }
            return nil
        }).first, let absolutePath = document.absolutePath {
            return (viewModel, URL(fileURLWithPath: absolutePath).standardizedFileURL, document.content)
        }
        guard FileManager.default.fileExists(atPath: candidate.path) else {
            throw EditorGravityMCPError.sourceNotFound(relative)
        }
        do {
            return (viewModel, candidate, try String(contentsOf: candidate, encoding: .utf8))
        } catch {
            throw EditorGravityMCPError.sourceReadFailed(relative, error.localizedDescription)
        }
    }

    private func sourcePosition(arguments: [String: Value], text: String) throws -> EditorSourceLocation {
        guard let line = arguments["line"]?.intValue, let character = arguments["character"]?.intValue, line >= 0, character >= 0 else {
            throw EditorGravityMCPError.invalidPosition
        }
        return EditorGravityLanguageService.editorLocation(lspLine: line, utf16Character: character, text: text)
    }

    private func requireProjectURL(_ viewModel: EditorViewModel) throws -> URL {
        guard let projectURL = viewModel.projectURL else { throw EditorGravityMCPError.noOpenProject }
        return projectURL
    }

    private func relativePath(_ fileURL: URL, projectURL: URL) -> String {
        String(fileURL.standardizedFileURL.path.dropFirst(projectURL.standardizedFileURL.path.count + 1))
    }

    private func lspRange(_ range: EditorSourceRange, text: String) -> [String: Any] {
        let start = EditorGravityLanguageService.lspPosition(from: range.start, text: text)
        let end = EditorGravityLanguageService.lspPosition(from: range.end, text: text)
        return [
            "start": ["line": start.line, "character": start.utf16Column],
            "end": ["line": end.line, "character": end.utf16Column]
        ]
    }

    private static func pathProperty() -> Value {
        .object(["type": .string("string"), "description": .string("Project-relative .ada or .gravity path. Defaults to the active Gravity document.")])
    }

    private static func objectSchema(properties: [String: Value] = [:], required: [String] = []) -> Value {
        var schema: [String: Value] = ["type": .string("object"), "properties": .object(properties)]
        if !required.isEmpty { schema["required"] = .array(required.map(Value.string)) }
        return .object(schema)
    }

    private func json(_ value: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
        guard let text = String(data: data, encoding: .utf8) else { throw EditorAIError.invalidResponse }
        return text
    }
}

private enum EditorGravityMCPError: Error, LocalizedError {
    case noOpenProject
    case noActiveGravityDocument
    case invalidSourcePath(String)
    case sourceNotFound(String)
    case sourceReadFailed(String, String)
    case invalidPosition

    var errorDescription: String? {
        switch self {
        case .noOpenProject: "Open an Ada project in Ada Editor first."
        case .noActiveGravityDocument: "Open a .ada or .gravity source file, or provide path."
        case let .invalidSourcePath(path): "Invalid project-relative Gravity source path: \(path)."
        case let .sourceNotFound(path): "Gravity source file was not found: \(path)."
        case let .sourceReadFailed(path, message): "Could not read Gravity source \(path): \(message)"
        case .invalidPosition: "Provide a non-negative zero-based LSP line and UTF-16 character offset."
        }
    }
}

/// A snapshot belongs to one open desktop workspace. Only the current baseline survives a request.
@MainActor
final class EditorAgentScriptDraft {
    struct Problem: LocalizedError {
        let message: String
        var errorDescription: String? { message }
        init(_ message: String) { self.message = message }
    }

    private struct Snapshot: Sendable {
        let projectURL: URL
        let project: AdaProject
        let root: String
        let disk: [String: Data]
        let files: [AdaScriptCompilerSource]
        let revision = UUID().uuidString

        func matches(_ other: Self) -> Bool {
            projectURL == other.projectURL && project == other.project && disk == other.disk && files.count == other.files.count
                && zip(files, other.files).allSatisfy {
                    $0.path.utf8.elementsEqual($1.path.utf8) && $0.source.utf8.elementsEqual($1.source.utf8)
                }
        }

        func relative(_ path: String) throws -> String {
            guard path.hasPrefix(root + "/"), path.utf8.count <= 512,
                  path.lowercased().hasSuffix(".ada"), !path.contains("\\"), !path.contains(":"),
                  !path.unicodeScalars.contains(where: { $0.value < 32 }),
                  path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") }),
                  try AdaScriptModulePaths.canonicalSourcePath(path) == path
            else { throw Problem("Expected a canonical project path under \(root).") }
            let relative = String(path.dropFirst(root.count + 1))
            guard project.includesSource(relativePath: relative), !relative.hasPrefix("Libraries/") else {
                throw Problem("This source is excluded or belongs to a library.")
            }
            _ = try Self.checkedURL(path, in: projectURL)
            return relative
        }

        static func checkedURL(_ path: String, in root: URL) throws -> URL {
            var url = root
            for part in path.split(separator: "/") {
                url.appendPathComponent(String(part))
                guard (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) == nil,
                      url.resolvingSymlinksInPath().standardizedFileURL.pathComponents.starts(with: root.pathComponents)
                else { throw Problem("Linked paths are unavailable for draft checks.") }
            }
            return url
        }

        static func read(_ url: URL, buffers: [String: String]) throws -> Self {
            let base = url.resolvingSymlinksInPath().standardizedFileURL
            _ = try checkedURL(".ada/project.json", in: base)
            let project = try ProjectSystem.loadProject(at: base)
            guard project.build.system.isAdaScript else { throw Problem("Open an AdaScript project to inspect draft sources.") }
            let root = project.paths.sources ?? "Sources"
            guard !root.contains(":"), !root.contains("\\"), !root.hasPrefix("."),
                  try AdaScriptModulePaths.canonicalSourcePath(root) == root,
                  !["Tools", "Commands"].contains(String(root.split(separator: "/").first ?? "")) else {
                throw Problem("Unsupported source root.")
            }
            let directory = try checkedURL(root, in: base)
            let directoryComponents = directory.resolvingSymlinksInPath().standardizedFileURL.pathComponents
            var texts: [String: String] = [:]
            var disk: [String: Data] = [:]
            let manager = FileManager.default
            if manager.fileExists(atPath: directory.path) {
                var readError: Error?
                guard let entries = manager.enumerator(
                    at: directory,
                    includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                    options: [.skipsHiddenFiles],
                    errorHandler: { _, error in readError = error; return false }
                ) else { throw Problem("Cannot enumerate project sources.") }
                for case let file as URL in entries {
                    let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                    if info.isSymbolicLink == true { throw Problem("Cannot inspect linked sources.") }
                    guard file.pathExtension.lowercased() == "ada", info.isRegularFile == true else { continue }
                    let fileComponents = file.resolvingSymlinksInPath().standardizedFileURL.pathComponents
                    guard fileComponents.starts(with: directoryComponents) else {
                        throw Problem("Cannot inspect sources outside the project source root.")
                    }
                    let name = fileComponents.dropFirst(directoryComponents.count).joined(separator: "/")
                    guard project.includesSource(relativePath: name) else { continue }
                    let path = root + "/" + name
                    let safeURL = try checkedURL(path, in: base)
                    let bytes = try Data(contentsOf: safeURL)
                    guard let text = String(data: bytes, encoding: .utf8) else { throw Problem("Invalid UTF-8 in \(path).") }
                    disk[name] = bytes
                    texts[name] = buffers[path] ?? text
                }
                if let readError { throw readError }
            }
            let empty = Self(projectURL: base, project: project, root: root, disk: disk, files: [])
            for (path, text) in buffers where path.hasPrefix(root + "/") && path.lowercased().hasSuffix(".ada") {
                let name = String(path.dropFirst(root.count + 1))
                if project.includesSource(relativePath: name) { texts[try empty.relative(path)] = text }
            }
            let files = texts.map { AdaScriptCompilerSource(path: $0.key, source: $0.value) }
                + (try AdaScriptLibraryLock.load(at: base).loadSources(at: base))
            return Self(projectURL: base, project: project, root: root, disk: disk, files: files.sorted { $0.path < $1.path })
        }

        func overlay(_ values: [Value]) throws -> [AdaScriptCompilerSource] {
            var paths: Set<String> = []
            var changes: [String: String] = [:]
            var bytes = 0
            guard !values.isEmpty, values.count <= 64 else { throw Problem("Supply 1 to 64 source replacements.") }
            for value in values {
                guard let item = value.objectValue, item.count == 2,
                      let path = item["path"]?.stringValue, let content = item["content"]?.stringValue else {
                    throw Problem("Only path and complete content are supported.")
                }
                bytes += content.utf8.count
                let name = try relative(path)
                guard bytes <= 512_000, paths.insert(name.lowercased()).inserted,
                      !files.contains(where: { $0.path != name && $0.path.lowercased() == name.lowercased() })
                else { throw Problem("Duplicate path or draft larger than 512000 bytes.") }
                changes[name] = content
            }
            return files.filter { changes[$0.path] == nil } + changes.map { .init(path: $0.key, source: $0.value) }
        }
    }

    private let projectURL: URL?

    init(projectURL: URL? = nil) { self.projectURL = projectURL }

    private var observedPolicy: AdaScriptContractMode?
    private var baseline: (snapshot: Snapshot, analysis: AdaScriptDraftAnalysis)?
    private var generation = 0

    func reset() {
        generation &+= 1
        baseline = nil
        observedPolicy = nil
    }

    private func snapshot() throws -> Snapshot {
        if let projectURL {
            return try Snapshot.read(projectURL, buffers: EditorMobileDraftBuffers.current(in: projectURL))
        }
        guard let editor = EditorAgentMCPTools.shared.activeViewModel, let url = editor.projectURL else {
            throw Problem("Open an Ada project first.")
        }
        var buffers: [String: String] = [:]
        for case let .text(document) in editor.workbench.openDocuments where document.language == .ada && document.isDirty {
            buffers[document.relativePath] = document.content
        }
        return try Snapshot.read(url, buffers: buffers)
    }

    /// Legacy hosted file schemas cannot carry a revision. Keep their turn
    /// bound to the policy the agent actually saw when requesting context.
    func verifyPolicy() throws {
        if let observedPolicy, let projectURL,
           try ProjectSystem.loadProject(at: projectURL).build.adaScriptContracts != observedPolicy {
            throw Problem("Contracts setting changed. Refresh editor.adascript.context and recheck the draft.")
        }
    }

    func verify(_ revision: String) throws {
        guard let baseline, baseline.snapshot.revision == revision, try baseline.snapshot.matches(snapshot()) else {
            throw Problem("Stale revision. Refresh editor.adascript.context and recheck the draft.")
        }
    }

    func run(_ arguments: [String: Value], checking: Bool) async throws -> String {
        try Task.checkCancellation()
        generation &+= 1
        let ticket = generation
        let current = try snapshot()
        if baseline?.snapshot.matches(current) == false { baseline = nil }
        if checking {
            guard let revision = arguments["revision"]?.stringValue, baseline?.snapshot.revision == revision else {
                throw Problem("Stale revision. Refresh editor.adascript.context before checking.")
            }
        }
        let mode = current.project.build.adaScriptTypeChecking
        let context = current.project.scriptContext()
        let original: AdaScriptDraftAnalysis
        if let baseline {
            original = baseline.analysis
        } else {
            original = try await AdaScriptDraftAnalysis.analyze(
                sources: current.files,
                mode: mode,
                contracts: current.project.build.adaScriptContracts,
                context: context
            )
        }
        let state = baseline?.snapshot ?? current
        let response: String
        if checking {
            guard arguments.count == 2, let values = arguments["files"]?.arrayValue else { throw Problem("Expected revision and files.") }
            let sources = try state.overlay(values)
            let draft = try await AdaScriptDraftAnalysis.analyze(
                sources: sources,
                mode: mode,
                contracts: current.project.build.adaScriptContracts,
                previous: original,
                context: context
            )
            response = try Self.presentation(state).report(original: original, draft: draft)
        } else {
            guard arguments.keys.allSatisfy({ ["symbol", "conditions", "examples"].contains($0) }),
                  arguments["symbol"] == nil || arguments["symbol"]?.stringValue != nil else {
                throw Problem("Expected an optional symbol.")
            }
            response = try Self.context(state, original, arguments: arguments)
        }
        try Task.checkCancellation()
        guard ticket == generation, try current.matches(snapshot()) else { throw Problem("Sources changed during analysis. Refresh context.") }
        observedPolicy = state.project.build.adaScriptContracts
        baseline = (state, original)
        return response
    }

    private static func context(_ state: Snapshot, _ facts: AdaScriptDraftAnalysis, arguments: [String: Value]) throws -> String {
        let symbol = arguments["symbol"]?.stringValue ?? ""
        let conditions = arguments["conditions"]?.stringValue ?? ""
        let supplied = arguments["examples"]?.arrayValue ?? []
        guard arguments["conditions"] == nil || arguments["conditions"]?.stringValue != nil,
              arguments["examples"] == nil || arguments["examples"]?.arrayValue != nil,
              supplied.count <= 8, conditions.utf8.count <= 768, symbol.utf8.count <= 256 else {
            throw Problem("Supply a short symbol, conditions and up to eight examples.")
        }
        let examples = try supplied.map { example -> [String: String] in
            guard let item = example.objectValue, item.count == 2, let input = item["input"]?.stringValue,
                  let expected = item["expected"]?.stringValue, input.utf8.count + expected.utf8.count <= 128 else {
                throw Problem("Examples require short input and expected strings.")
            }
            return ["input": input, "expected": expected]
        }
        return try presentation(state).context(facts, symbol: symbol, conditions: conditions, examples: examples)
    }

    private static func presentation(_ state: Snapshot) throws -> AdaScriptDraftPresentation {
        let project = state.project
        let plugins = try EditorAdaScriptRuntimePluginResolver.resolve(project.runtime.plugins)
        let entry = project.runtime.entry
        return AdaScriptDraftPresentation(
            revision: state.revision,
            root: state.root,
            typeMode: project.build.adaScriptTypeChecking,
            contracts: project.build.adaScriptContracts,
            entry: [entry.scene, entry.startupSystem, entry.view].compactMap { $0 },
            plugins: plugins.pluginIDs.map(\.rawValue)
        )
    }
}
