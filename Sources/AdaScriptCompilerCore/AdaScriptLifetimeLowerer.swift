/// Removes authored parameter qualifiers only after the mandatory module check.
/// Gravity accepts a single identifier for a parameter type. The native compiler
/// needs to distinguish a synchronous callable from an ordinary dynamic value.
public enum AdaScriptLifetimeLowerer {
    private static func needsStorageLowering(_ source: String) -> Bool {
        source.contains("@") && ["frame", "scene", "borrow"].contains(where: source.contains)
    }

    /// Resolve slot references against the full module before the import pass
    /// flattens aliases. Callers keep the original syntax for user diagnostics.
    /// The VM and native emitters request source notes for release diagnostics.
    public static func storage(
        in sources: [AdaScriptCompilerSource], emitSourceNotes: Bool = false
    ) throws -> [AdaScriptCompilerSource] {
        guard sources.contains(where: { needsStorageLowering($0.source) }),
            let analysis = AdaScriptLifetimeAnalysis.analyze(sources, emitSourceNotes: emitSourceNotes)
        else { return sources }
        if let failure = analysis.findings.first {
            throw AdaScriptContractReport.Failure(description: "\(failure.path ?? ""): \(failure.message)")
        }
        return try sources.map { input in
            let key = try AdaScriptModulePaths.canonicalSourcePath(input.path)
            guard let edits = analysis.edits[key] else {
                return input
            }
            var result = Array(input.source)
            var last = result.count
            for (range, value) in edits.sorted(by: { $0.key.lowerBound > $1.key.lowerBound }) {
                guard range.upperBound <= last else {
                    throw AdaScriptContractReport.Failure(description: "\(input.path): overlapping lifetime expressions.")
                }
                let newlines = result[range].filter(\.isNewline)
                result.replaceSubrange(range, with: Array(value) + newlines)
                last = range.lowerBound
            }
            return .init(path: input.path, source: String(result))
        }
    }

    static func standalone(_ source: String) -> String {
        guard needsStorageLowering(source), !source.contains("__adaLifetime") else {
            return source
        }
        // A malformed input must still fail at the compiler boundary.
        return (try? storage(in: [.init(path: "Standalone.ada", source: source)], emitSourceNotes: true).first?.source) ?? source
    }

    static func parameters(in source: String, native: Bool) -> String {
        guard source.contains("@"), source.contains("noescape") || source.contains("borrow") else {
            return source
        }
        let file = LifetimeFile(.init(path: "Parameters.ada", source: source))
        var changes: [(Range<Int>, String)] = []
        for (_, function) in file.functions {
            for parameter in function.syntax.parameters {
                guard let attribute = parameter.lifetimeRange, let index = file.indices[attribute.start], index > 0,
                    let end = parameter.typeRange?.end, let finish = file.ends[end],
                    let type = parameter.declaredType
                else { continue }
                let replacement: String
                if parameter.lifetime == .noescape {
                    replacement = native ? ": AdaLifetimeNoescape" : ""
                } else if case .list = type {
                    replacement = ": List"
                } else {
                    replacement = ": " + type.displayName
                }
                let range = file.tokens[index - 1].startOffset..<file.tokens[finish].endOffset
                changes.append((range, replacement))
            }
        }
        var result = Array(source)
        for (range, value) in changes.sorted(by: { $0.0.lowerBound > $1.0.lowerBound }) {
            let newlines = result[range].filter(\.isNewline)
            result.replaceSubrange(range, with: Array(value) + newlines)
        }
        return String(result)
    }
}
