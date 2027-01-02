import Foundation

/// Instruments community gameplay before compilation. Unsupported syntax fails closed.
/// This is a restricted scripting profile, not an operating-system process sandbox.
public enum AdaScriptCommunityLowerer {
    public static func validate(source: String, allowsProjectInputBinding: Bool = false) throws {
        // Interpolation can contain executable expressions hidden from this lexer.
        guard !source.contains("\\(") else { throw Failure.unsupportedSyntax }
        var lexer = Lexer(source: source)
        let tokens = lexer.lex()
        guard !tokens.contains(where: { $0.kind == .punctuation && $0.text == "'" }) else { throw Failure.unsupportedSyntax }
        let forbidden: Set<String> = [
            "System", "Fiber", "Class", "Object", "exit", "input", "extern", "view", "toClass",
            "AdaAssets", "AdaAsyncHost", "AdaAsyncOperation", "AdaAsyncResult", "AdaAttachedComponent", "AdaAttachedResource", "AdaCommands",
            "AdaComponent", "AdaComponentFactory", "AdaComponentValue", "AdaInputActions", "AdaMultiplayer", "AdaNetworkCommandFactory",
            "AdaNetworkCommandValue", "AdaNetworkValue", "AdaQuery", "AdaQueryRow", "AdaRemoteCommand", "AdaResource",
            "AdaSaveWriter", "AdaScriptableContext", "AdaSystemContext", "AdaTaskRuntime", "AdaUGCBudget", "AdaWorldContext"
        ]
        let coreTypes: Set<String> = ["Math", "String", "List", "Map", "Int", "Float", "Bool", "Range", "Closure", "Function"]
        let signatureTypes = signatureTypeOffsets(in: source)
        let declaresInput = allowsProjectInputBinding && tokens.indices.contains { index in
            index + 3 < tokens.count && tokens[index].text == "var" && tokens[index + 1].text == "input" &&
                tokens[index + 2].text == ":" && tokens[index + 3].text == "Input"
        }
        for index in tokens.indices where tokens[index].kind == .identifier {
            let token = tokens[index]
            // Project tests can contain an authored Input resource binding. Keep the
            // standalone Gravity input function and references to it forbidden.
            if declaresInput, token.text == "input", index + 1 < tokens.count,
               tokens[index + 1].text == "." || tokens[index + 1].text == ":" { continue }
            if forbidden.contains(token.text) || token.text.hasPrefix("__") ||
                (token.text == "class" && index > 0 && tokens[index - 1].text == ".") {
                throw Failure.forbiddenAPI(token.text)
            }
            if coreTypes.contains(token.text) {
                let following = tokens.dropFirst(index + 1)
                let directCall = following.first?.text == "("
                let memberCall = following.count >= 3 && following.first?.text == "." && tokens[index + 3].text == "("
                let annotation = index > 0 && [":", "is"].contains(tokens[index - 1].text)
                guard directCall || memberCall || annotation || signatureTypes.contains(token.startOffset) else {
                    throw Failure.forbiddenAPI("mutable core type " + token.text)
                }
            }
        }
    }

    /// Only parsed, erased type positions may use a primitive name as part of
    /// a signature. A core type used as an expression remains restricted.
    private static func signatureTypeOffsets(in source: String) -> Set<Int> {
        guard source.contains("->") || source.contains("borrow") || source.contains("noescape") else { return [] }
        let file = LifetimeFile(.init(path: "Community.ada", source: source))
        var result = Set<Int>()
        for (_, function) in file.functions {
            if let body = function.bodyRange, body.lowerBound >= 2, let type = function.syntax.returnType,
               type.isLifetimeScalar, file[body.lowerBound - 2] == type.displayName {
                result.insert(file.tokens[body.lowerBound - 2].startOffset)
            }
            for parameter in function.syntax.parameters where parameter.lifetime != nil {
                guard let range = parameter.typeRange, let first = file.indices[range.start],
                      let last = file.ends[range.end], first <= last else { continue }
                for index in first...last where ["Int", "Float", "Bool"].contains(file[index]) {
                    result.insert(file.tokens[index].startOffset)
                }
            }
        }
        return result
    }

    public static func instrument(source: String) throws -> String {
        var lexer = Lexer(source: source)
        let tokens = lexer.lex()
        var insertions = Set<Int>()
        for index in tokens.indices where tokens[index].kind == .identifier && ["func", "while", "for", "repeat"].contains(tokens[index].text) {
            var cursor = index + 1
            var parentheses = 0
            var found = false
            while cursor < tokens.count {
                let text = tokens[cursor].text
                if text == "(" { parentheses += 1 }
                if text == ")" { parentheses -= 1 }
                if parentheses == 0 && text == "{" {
                    insertions.insert(tokens[cursor].endOffset)
                    found = true
                    break
                }
                if parentheses == 0 && text == ";" { break }
                cursor += 1
            }
            guard found else { throw Failure.unsupportedSyntax }
        }
        var characters = Array(source)
        let check = Array(" if (!__adaUGCBudget.check()) { Fiber.abort(\"Community execution limit exceeded\"); } ")
        for offset in insertions.sorted(by: >) { characters.insert(contentsOf: check, at: offset) }
        return String(characters)
    }

    public enum Failure: Error, LocalizedError {
        case forbiddenAPI(String)
        case unsupportedSyntax
        public var errorDescription: String? {
            switch self {
            case .forbiddenAPI(let name): "Community games cannot use \(name)."
            case .unsupportedSyntax: "This script uses syntax unsupported by the community player."
            }
        }
    }
}
