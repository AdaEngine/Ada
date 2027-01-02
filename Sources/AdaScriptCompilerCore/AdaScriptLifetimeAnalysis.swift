import Foundation

/// A snapshot of the authored file. Token indices remain valid throughout checking.
/// Replacement text is applied only after every file in the module has been checked.
struct LifetimeFile {
    let path: String
    let document: AdaScriptParsedDocument
    let pairs: [Int: Int]
    let indices: [AdaScriptSourcePosition: Int]
    let ends: [AdaScriptSourcePosition: Int]

    var tokens: [AdaScriptAnalysisToken] { document.tokens }

    init(_ input: AdaScriptCompilerSource) {
        path = (try? AdaScriptModulePaths.canonicalSourcePath(input.path)) ?? input.path
        let parsed = AdaScriptSyntaxParser(source: input.source, path: path).parse()
        document = parsed
        var stack: [Int] = []
        var pairs: [Int: Int] = [:]
        var indices: [AdaScriptSourcePosition: Int] = [:]
        var ends: [AdaScriptSourcePosition: Int] = [:]
        let closers = ["(": ")", "[": "]", "{": "}"]
        for (index, token) in parsed.tokens.enumerated() {
            indices[token.range.start] = index
            ends[token.range.end] = index
            if closers[token.text] != nil {
                stack.append(index)
            } else if let last = stack.last, closers[parsed.tokens[last].text] == token.text {
                stack.removeLast()
                pairs[index] = last
                pairs[last] = index
            }
        }
        self.pairs = pairs
        self.indices = indices
        self.ends = ends
    }

    subscript(_ index: Int) -> String {
        tokens.indices.contains(index) ? tokens[index].text : ""
    }

    /// Keep nested parameters, arguments and array elements together.
    func split(_ range: Range<Int>, at separator: String = ",") -> [Range<Int>] {
        guard !range.isEmpty else {
            return []
        }
        var result: [Range<Int>] = []
        var start = range.lowerBound
        var index = start
        while index < range.upperBound {
            if self[index] == separator {
                result.append(start..<index)
                start = index + 1
            }
            index = max(index, pairs[index] ?? index) + 1
        }
        result.append(start..<range.upperBound)
        return result
    }

    var functions: [(owner: String?, function: AdaScriptParsedFunction)] {
        var result = document.functions.map { (nil as String?, $0) }
        for type in document.types {
            result += type.functions.map { (type.syntax.name, $0) }
        }
        return result
    }
}

/// Mandatory lifetime checking is deliberately independent of the optional contract policy.
final class AdaScriptLifetimeAnalysis {
    typealias Finding = AdaScriptDraftAnalysis.Finding
    let files: [LifetimeFile]
    let components: Set<String>
    var findings: [Finding] = []
    var slots: [String: LifetimeSlot] = [:]
    var claimed: [String: Set<Int>] = [:]
    var edits: [String: [Range<Int>: String]] = [:]
    private var emitSourceNotes = false
    var allocations: [String: Set<Int>] = [:]
    var calls: [LifetimeTarget.Key: [Call]] = [:]
    var effects = Effects()
    var qualifiedNames = Set<String>()
    var qualifiedFunctions = Set<LifetimeTarget.Key>()
    var directCallbacks = Set<LifetimeTarget.Key>()

    func change(_ file: LifetimeFile, _ range: Range<Int>, _ text: String) {
        edits[file.path, default: [:]][range] = text
    }

    func allocate(_ file: LifetimeFile, at index: Int) {
        allocations[file.path, default: []].insert(file.tokens[index].startOffset)
    }

    init(_ sources: [AdaScriptCompilerSource]) {
        let files = sources.sorted { $0.path < $1.path }.map(LifetimeFile.init)
        self.files = files
        let queries = files.flatMap { $0.document.syntax.annotations }.filter { $0.name == "query" }
        components = Set(queries.flatMap(\.arguments).map { String($0.prefix { !$0.isWhitespace }) })
    }

    static func analyze(
        _ sources: [AdaScriptCompilerSource], emitSourceNotes: Bool = false
    ) -> AdaScriptLifetimeAnalysis? {
        guard
            sources.contains(where: { input in
                let source = input.source
                return source.contains("borrow") || source.contains("noescape") || source.contains("__adaLifetime")
                    || source.contains("AdaLifetimeNoescape")
                    || source.contains("adaLifetime")
                    || (source.contains("@") && (source.contains("frame") || source.contains("scene")))
            })
        else { return nil }
        let analysis = AdaScriptLifetimeAnalysis(sources)
        analysis.emitSourceNotes = emitSourceNotes
        for file in analysis.files { analysis.checkSignatures(in: file) }
        if analysis.findings.isEmpty,
            analysis.files.contains(where: { file in
                file.document.syntax.annotationUses.contains { ["borrow", "noescape", "frame", "scene"].contains($0.name) }
            }) {
            analysis.collectStorage()
            analysis.checkBodies()
            analysis.checkForwarding()
            analysis.verifyEffects()
            analysis.checkModuleInitializers()
            analysis.unclaimed()
        }
        return analysis
    }

    /// Preserve the original span across imports, type erasure and generated
    /// accessors. Gravity associates this comment with the next postfix token
    /// at compile time. It never becomes a script string or a runtime argument.
    func site(_ file: LifetimeFile, _ first: Int, _ last: Int, _ operation: String, _ origin: Origin?) -> String {
        guard emitSourceNotes, let origin else {
            return ""
        }
        func safe(_ value: String, bytes: Int = 200) -> String {
            var suffix = value.suffix(bytes)
            while suffix.utf8.count > bytes { suffix.removeFirst() }
            var result = ""
            for scalar in suffix.unicodeScalars {
                if scalar == "*" || scalar.value < 32 || scalar.value == 0x2028 || scalar.value == 0x2029 {
                    result.append("_")
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
            return result
        }
        func position(_ location: AdaScriptSourcePosition) -> String {
            "\(location.line + 1):\(location.utf16Column + 1)"
        }
        let start = file.tokens[first].range.start
        let end = file.tokens[last].range.end
        let use = "\(safe(file.path)):\(position(start))-\(position(end))"
        let declaration = "\(safe(origin.path)):\(position(origin.range.start))-\(position(origin.range.end))"
        return "/*$ada:\(use) \(operation), '\(safe(origin.name, bytes: 64))' declared at \(declaration)*/"
    }

    func report(_ file: LifetimeFile, _ range: AdaScriptSourceRange, _ reason: String, _ operation: String, _ repair: String) {
        let finding = Finding(
            category: "lifetime." + reason,
            path: file.path,
            range: range,
            message: operation + " " + repair,
            blocking: true,
            hint: repair
        )
        if !findings.contains(finding) { findings.append(finding) }
    }

    private func invalid(_ file: LifetimeFile, _ range: AdaScriptSourceRange, _ detail: String) {
        report(
            file,
            range,
            "signature",
            detail,
            "Use data: @borrow Buffer or read: @noescape () -> Int in a typed synchronous function."
        )
    }

    private func checkSignatures(in file: LifetimeFile) {
        var claimed = Set<AdaScriptSourcePosition>()
        for (_, function) in file.functions {
            let syntax = function.syntax
            for parameter in syntax.parameters {
                guard let attribute = parameter.lifetimeRange else { continue }
                qualifiedNames.insert(syntax.name)
                qualifiedFunctions.insert(.init(path: file.path, start: syntax.range.start))
                claimed.insert(attribute.start)
                guard !syntax.isAsync, function.bodyRange != nil, syntax.returnType != nil,
                    syntax.parameters.allSatisfy({ $0.declaredType != nil }),
                    Set(syntax.parameters.map(\.name)).count == syntax.parameters.count,
                    !parameter.hasDefaultValue, let type = parameter.declaredType, let end = parameter.typeRange?.end,
                    let last = file.ends[end],
                    [",", ")"].contains(file[last + 1])
                else {
                    invalid(file, attribute, "Invalid type or modifier on '\(parameter.name)' in '\(syntax.name)'.")
                    continue
                }
                switch (parameter.lifetime, type) {
                case (.borrow, .list(let element)) where isData(element, in: file):
                    break
                case (.borrow, .named(let name)) where isClassOrComponent(name, in: file):
                    break
                case let (.noescape, .viewBuilder(parameters, result))
                where parameters.allSatisfy(\.isLifetimeScalar) && (result.isLifetimeScalar || result == .void):
                    break
                default:
                    invalid(file, attribute, "Incompatible lifetime and type '\(type.displayName)' for '\(parameter.name)'.")
                }
            }
        }
        for index in file.tokens.indices {
            let token = file.tokens[index]
            if token.text == "@", AdaScriptParameterSyntax.Lifetime(rawValue: file[index + 1]) != nil,
                !claimed.contains(token.range.start) {
                invalid(file, token.range, "Misplaced @\(file[index + 1]).")
            } else if AdaScriptParameterSyntax.Lifetime(rawValue: token.text) != nil,
                ["(", ",", ":"].contains(file[index - 1]), file.tokens.indices.contains(index + 1),
                file.tokens[index + 1].kind == .identifier {
                invalid(file, token.range, "Bare '\(token.text)' is not a parameter attribute.")
            } else if token.kind == .identifier,
                token.text.hasPrefix("__adaLifetime") || token.text.hasPrefix("adaLifetime") || token.text == "AdaLifetimeNoescape" {
                report(
                    file,
                    token.range,
                    "unverified",
                    "Reserved lifetime operation '\(token.text)'.",
                    "Use a checked source declaration."
                )
            }
        }
    }

    private func isClassOrComponent(_ name: String, in file: LifetimeFile) -> Bool {
        guard let (_, declaration) = type(name, from: file) else {
            return components.contains(name)
        }
        return declaration.syntax.kind == .class || declaration.syntax.annotations.contains { $0.name == "component" }
    }

    private func isData(_ type: AdaScriptType, in file: LifetimeFile) -> Bool {
        switch type {
        case .named(let name): isClassOrComponent(name, in: file)
        case .list(let element): isData(element, in: file)
        default: type.isLifetimeScalar || type == .null || type == .string
        }
    }
}

extension AdaScriptType {
    func resolvingAliases(in document: AdaScriptParsedDocument) -> Self {
        switch self {
        case .list(let item):
            return .list(item.resolvingAliases(in: document))
        case .named(let name):
            for item in document.syntax.imports {
                if case .selected(let names) = item.kind,
                    let binding = names.first(where: { $0.localName == name }) {
                    return .named(binding.name)
                }
            }
            return self
        default: return self
        }
    }

    // Internal only. It cannot be named by a script or used as a callback type.
    static let reflectedScalar = Self.named("$ReflectedScalar")
    var isLifetimeScalar: Bool { self == .int || self == .float || self == .bool || self == .reflectedScalar }
}
