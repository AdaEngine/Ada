import AdaScriptCompilerCore
import Foundation

/// The host interprets slot declarations, never provider names or script-supplied OS paths.
struct EditorSystemManifest: Decodable, Equatable, Sendable {
    enum Kind: String, Decodable, Sendable { case panel, service, speech }
    enum Right: String, Decodable, Sendable { case read, write, delete }
    enum RootKind: String, Decodable, Sendable { case package, storage, workspace, folder, file }

    struct Root: Decodable, Equatable, Sendable {
        let id: String
        let kind: RootKind
        let path: String?
        let access: [Right]
        var needsSelection: Bool { kind == .folder || kind == .file }
    }

    struct Endpoint: Decodable, Equatable, Sendable {
        let id: String
        let method: String
        let operation: String
        let url: String
        let credential: String?

        var isLocal: Bool { url.hasPrefix("http://") }

        func validate() throws {
            let post = ["postJSON", "streamJSON"].contains(operation)
            guard (post || ["getJSON", "getText", "getBytes", "download"].contains(operation)),
                  method == (post ? "POST" : "GET"), url.utf8.count <= 512,
                  let parts = URLComponents(string: url), parts.query == nil, parts.fragment == nil,
                  parts.user == nil, parts.password == nil, !parts.percentEncodedPath.contains("*"),
                  let host = parts.host, !host.isEmpty, !host.contains("*") else { throw Failure.manifest }
            if isLocal {
                guard EditorSystemManifest.loopback(host), let port = parts.port, (1...65_535).contains(port),
                      credential == nil, url == "http://\(host):\(port)" + parts.percentEncodedPath else { throw Failure.manifest }
                _ = try EditorStudioNetworkPolicy.Destination("https://local.invalid" + parts.percentEncodedPath, pattern: true)
            } else {
                guard credential.map(EditorSystemManifest.validID) != false else { throw Failure.manifest }
                _ = try EditorStudioNetworkPolicy.Destination(url, pattern: true)
            }
        }
    }

    struct Program: Decodable, Equatable, Sendable {
        let id: String
        let file: String?
        let arguments: [[String]]
        let timeoutSeconds: Int?
        let maximumInputBytes: Int?

        func permits(_ values: [String]) -> Bool {
            arguments.contains { vector in
                values.count == vector.count && zip(values, vector).allSatisfy { $0.utf8.elementsEqual($1.utf8) }
            }
        }
    }

    struct Peer: Decodable, Equatable, Sendable {
        enum Transport: String, Decodable, Sendable { case tcp, tls, udp, ws, wss }
        enum Direction: String, Decodable, Sendable { case connect, bind, listen }
        let id: String
        let transport: Transport
        let direction: Direction
        let host: String
        let port: Int
        let path: String?

        /// Names resolve to public addresses only. All other destinations must
        /// appear in canonical numeric form in the review, including loopback.
        private var validHost: Bool {
            let labels = host.split(separator: ".", omittingEmptySubsequences: false)
            guard labels.count >= 2 else {
                return false
            }
            if labels.last?.first?.isLetter == true {
                return labels.allSatisfy {
                    $0.utf8.count <= 63 && $0.last != "-" && $0.wholeMatch(of: /[a-zA-Z0-9][a-zA-Z0-9-]*/) != nil
                }
            }
            return labels.count == 4 && labels.allSatisfy { UInt8($0).map { String($0) } == String($0) }
        }

        func validate() throws {
            let local = EditorSystemManifest.loopback(host)
            guard (1...65_535).contains(port), host.utf8.count <= 253,
                  local || validHost,
                  direction == .connect || (local && ((direction == .listen && transport == .tcp) || (direction == .bind && transport == .udp))),
                  transport != .ws || local else { throw Failure.manifest }
            if transport == .ws || transport == .wss {
                guard let path, path.hasPrefix("/"), !path.hasPrefix("//"), path.utf8.count <= 512,
                      path.utf8.allSatisfy({ (33...126).contains($0) }), !path.contains("*"), !path.contains("?"), !path.contains("#") else { throw Failure.manifest }
                _ = try EditorStudioNetworkPolicy.Destination("https://socket.invalid" + path, pattern: true)
            } else if path != nil { throw Failure.manifest }
        }
    }

    struct Speech: Decodable, Equatable, Sendable {
        let name: String
        let languages: [String]
        let format: String
    }

    struct Module: Decodable, Equatable, Sendable {
        struct Function: Decodable, Equatable, Sendable {
            let id: String
            let arguments: [String]
            let result: String
            let release: String?
            let writable: Bool?
            let nullable: Bool?
            let sized: Bool?
        }
        let id: String
        let library: String
        let dependencies: [String]
        let functions: [Function]
    }

    typealias Failure = EditorStudioPluginManifest.Failure
    let entry: String
    let kind: Kind
    let roots: [Root]?
    let endpoints: [Endpoint]?
    let programs: [Program]?
    let peers: [Peer]?
    let modules: [Module]?
    let speech: Speech?

    static func loopback(_ host: String) -> Bool { host == "127.0.0.1" || host == "[::1]" }

    static func validID(_ value: String) -> Bool {
        value.utf8.count <= 64 && value.wholeMatch(of: /[a-zA-Z][a-zA-Z0-9_.-]*/) != nil
    }

    static func validPath(_ value: String) -> Bool {
        guard value.utf8.count <= 2_048, !value.contains("\\"), !value.contains(":"),
              !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            return false
        }
        return value.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { name in
            let stem = name.split(separator: ".", omittingEmptySubsequences: false).first?.uppercased() ?? ""
            return !name.isEmpty && name.utf8.count <= 255 && !name.hasSuffix(".") && !name.hasSuffix(" ") &&
                !["CON", "NUL", "AUX", "PRN"].contains(stem) && stem.wholeMatch(of: /(COM|LPT)[0-9]/) == nil
        }
    }

    var permissions: Set<String> {
        var result = Set((roots ?? []).flatMap(\.access).map { "workspace." + $0.rawValue })
        if endpoints?.isEmpty == false { result.insert("network") }
        if peers?.isEmpty == false { result.insert("sockets") }
        if programs?.isEmpty == false { result.insert("process") }
        if modules?.isEmpty == false { result.insert("native") }
        if speech != nil { result.insert("speech") }
        return result
    }

    var selections: Set<String> {
        let files = (roots ?? []).filter(\.needsSelection).map(\.id)
        let programs = (programs ?? []).filter { $0.file == nil }.map(\.id)
        return Set(files + programs + (endpoints ?? []).compactMap(\.credential))
    }

    func validate(signed: Bool) throws {
        let files = roots ?? []
        let web = endpoints ?? []
        let tools = programs ?? []
        let connections = peers ?? []
        let libraries = modules ?? []
        var ids = files.map(\.id) + web.map(\.id) + tools.map(\.id)
        ids += connections.map(\.id) + libraries.map(\.id) + web.compactMap(\.credential)
        guard ids.count <= 32, Set(ids).count == ids.count, ids.allSatisfy(Self.validID), entry.hasSuffix(".ada"),
              signed || (EditorStudioPluginManifest.sourceLayout(of: entry) == .sources && libraries.isEmpty && kind != .speech),
              (kind == .speech) == (speech != nil) else { throw Failure.manifest }
        for root in files {
            guard !root.access.isEmpty, Set(root.access).count == root.access.count,
                  root.kind != .package || root.access == [.read],
                  root.kind == .workspace ? root.path.map(Self.validPath) == true : root.path == nil else { throw Failure.manifest }
        }
        for endpoint in web { try endpoint.validate() }
        for peer in connections { try peer.validate() }
        for library in libraries { try library.validate() }
        for program in tools {
            guard (program.file != nil) == signed, (1...32).contains(program.arguments.count),
                  (1...3_600).contains(program.timeoutSeconds ?? 60), (0...67_108_864).contains(program.maximumInputBytes ?? 0),
                  program.arguments.allSatisfy({ vector in
                      vector.count <= 64 && vector.allSatisfy { $0.utf8.count <= 4_096 && !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }
                  }) else { throw Failure.manifest }
        }
        if let speech {
            guard signed, permissions == ["speech", "process"], tools.count == 1, !speech.name.isEmpty, speech.name.utf8.count <= 128,
                  (1...32).contains(speech.languages.count), Set(speech.languages).count == speech.languages.count,
                  speech.languages.allSatisfy(Self.validID), speech.format == "f32le-16000-mono" else { throw Failure.manifest }
        }
    }

    /// Check declarations without loading a module, running a constructor or invoking activate.
    func inspect(
        _ sources: [AdaScriptCompilerSource], schema: AdaScriptToolSchema, studioVersion: AdaScriptVersion? = EditorAdaScriptStudioHost.version
    ) throws {
        guard schema.apiVersion == 5, entry == schema.sourcePath, !schema.platforms.contains(.iPadOS),
              Set(schema.permissions.map(\.rawValue)) == permissions else { throw Failure.manifest }
        let context = AdaScriptBuildContext.studio(version: studioVersion)
        let sources = try AdaScriptConditionalCompilation(sources: sources, context: context).sources
        for source in sources { try AdaScriptCommunityLowerer.validate(source: source.source) }
        let analysis = AdaScriptAnalyzer.analyze(sources: sources, context: context)
        try analysis.requireValidTypes(mode: .dynamic)
        guard analysis.typeIssues.isEmpty,
              let module = analysis.sources.first(where: { $0.syntax.path == entry }),
              let type = module.syntax.types.first(where: { $0.name == schema.className }) else { throw Failure.manifest }
        func has(_ name: String, count: Int) -> Bool {
            type.functions.contains { $0.name == name && !$0.isAsync && !$0.isStatic && $0.parameters.count == count }
        }
        guard has("activate", count: 1), has("onSystemEvent", count: 2),
              kind != .speech || has("onSpeechEvent", count: 2), kind != .service || has("run", count: 1) else { throw Failure.manifest }
    }
}
