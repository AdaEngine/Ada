import Foundation

public enum AdaScriptUIActionDeclarations {
    /// One parameter represents the named action's detached object payload.
    public static func acceptsPayloadType(_ type: String?) -> Bool {
        type == nil || type == "Any" || type == "Object"
    }

    /// Returns synchronous, void @uiAction methods with zero parameters or one payload parameter.
    public static func parse(
        sources: [AdaScriptCompilerSource], context: AdaScriptBuildContext = .init()
    ) throws -> [String: [String: Int]] {
        let result = analyze(sources: sources, context: context)
        if let diagnostic = result.diagnostics.first {
            throw Failure.invalidHandler(diagnostic)
        }
        return result.actions
    }

    /// Collects valid handlers while retaining positioned diagnostics for interactive tooling.
    public static func analyze(
        sources: [AdaScriptCompilerSource], context: AdaScriptBuildContext = .init()
    ) -> (actions: [String: [String: Int]], diagnostics: [AdaScriptModuleDiagnostic]) {
        let selection: AdaScriptConditionalCompilation
        do {
            selection = try AdaScriptConditionalCompilation(sources: sources, context: context)
        } catch {
            return ([:], [.init(message: error.message, path: error.path, range: error.range)])
        }
        var result: [String: [String: Int]] = [:]
        var diagnostics: [AdaScriptModuleDiagnostic] = []
        for source in selection.sources {
            let syntax = AdaScriptSyntaxParser(source: source.source, path: source.path).parse().syntax
            for type in syntax.types {
                for function in type.functions {
                    let annotations = function.annotations.filter { $0.name == "uiAction" }
                    guard let annotation = annotations.first else { continue }
                    guard annotations.count == 1, annotation.problem == nil, annotation.values.isEmpty,
                        type.annotations.contains(where: { $0.name == "scriptable" }),
                        !function.isAsync, !function.isStatic, function.parameters.count <= 1,
                        acceptsPayloadType(function.parameters.first?.declaredType?.displayName),
                        function.returnType == nil || function.returnType?.displayName == "Void",
                        result[type.name]?[function.name] == nil else {
                        diagnostics.append(.init(
                            message: "'\(type.name).\(function.name)' must be a synchronous @scriptable UI action with zero parameters or one payload",
                            path: source.path, range: annotation.range
                        ))
                        continue
                    }
                    result[type.name, default: [:]][function.name] = function.parameters.count
                }
            }
        }
        return (result, diagnostics)
    }

    private enum Failure: LocalizedError, CustomStringConvertible {
        case invalidHandler(AdaScriptModuleDiagnostic)

        var errorDescription: String? { description }

        var description: String {
            switch self {
            case let .invalidHandler(diagnostic):
                "\(diagnostic.path):\(diagnostic.range.start.line + 1): \(diagnostic.message)"
            }
        }
    }
}
