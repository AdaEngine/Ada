import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

public struct AdaScriptViewMacro: PeerMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in _: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard let view = declaration.as(StructDeclSyntax.self) else {
            throw MacroExpansionErrorMessage("@AdaScriptView requires a View struct")
        }
        let name = view.name.trimmedDescription
        let visibility = view.modifiers.contains { $0.name.text == "public" } ? "public " : ""
        var parameters: [String] = []
        var arguments: [String] = []
        var conversions: [String] = []
        let generics = view.genericParameterClause?.parameters.map { $0.name.text } ?? []
        var results = Set<String>()
        var slots: [String] = []
        for member in view.memberBlock.members {
            guard let property = member.decl.as(VariableDeclSyntax.self),
                  !property.modifiers.contains(where: { $0.name.text == "static" }) else { continue }
            for binding in property.bindings where binding.accessorBlock == nil {
                guard let label = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text,
                      let type = binding.typeAnnotation?.type, binding.initializer == nil else {
                    throw MacroExpansionErrorMessage("Export explicitly typed stored inputs without initializers")
                }
                if property.attributes.contains(where: { $0.as(AttributeSyntax.self)?.attributeName.trimmedDescription == "ViewBuilder" }) {
                    guard let function = type.as(FunctionTypeSyntax.self), function.effectSpecifiers == nil,
                        generics.contains(function.returnClause.type.trimmedDescription) else {
                        throw MacroExpansionErrorMessage("A @ViewBuilder input must return a generic View")
                    }
                    results.insert(function.returnClause.type.trimmedDescription)
                    var kinds: [String] = []
                    var encoded: [String] = []
                    var names: [String] = []
                    for parameter in function.parameters {
                        let input = "argument\(names.count)"
                        names.append(input)
                        switch parameter.type.trimmedDescription {
                        case "String": kinds.append(".string"); encoded.append(".string(\(input))")
                        case "Bool": kinds.append(".bool"); encoded.append(".bool(\(input))")
                        case "Float", "Double": kinds.append(".float"); encoded.append(".number(Double(\(input)))")
                        case "Int": kinds.append(".int"); encoded.append(".number(Double(\(input)))")
                        default: throw MacroExpansionErrorMessage("Unsupported builder argument in '\(label)'")
                        }
                    }
                    let signature = names.isEmpty ? "" : names.joined(separator: ", ") + " in "
                    arguments.append("\(label): { \(signature)content[\(slots.count)]([\(encoded.joined(separator: ", "))]) }")
                    slots.append(".init(\"\(label)\", parameters: [\(kinds.joined(separator: ", "))])")
                    continue
                }
                let index = parameters.count
                let field: String
                let kind: String
                switch type.trimmedDescription {
                case "String": field = "string"; kind = "string"
                case "Bool": field = "bool"; kind = "bool"
                case "Double": field = "number"; kind = "float"
                case "Float": field = "number.map(Float.init)"; kind = "float"
                default: throw MacroExpansionErrorMessage("Unsupported AdaScript view input '\(label)'")
                }
                parameters.append(".init(\"\(label)\", .\(kind))")
                conversions.append("guard let value\(index) = values[\(index)].\(field) else { throw UIDiagnostic(\"Invalid \(name).\(label)\") }")
                arguments.append("\(label): value\(index)")
            }
        }
        guard Set(generics) == results else {
            throw MacroExpansionErrorMessage("Each generic must be the result of a @ViewBuilder input")
        }
        let erased = generics.map { _ in "AnyView" }.joined(separator: ", ")
        let target = generics.isEmpty ? name : "\(name)<\(erased)>"
        let peer = DeclSyntax(stringLiteral: """
            @MainActor \(visibility)enum \(name)AdaScript {
                \(visibility)static let descriptor = NativeViewFactory(
                    "\(name)", parameters: [\(parameters.joined(separator: ", "))], slots: [\(slots.joined(separator: ", "))]
                ) { values, content in
                    \(conversions.joined(separator: "\n"))
                    return AnyView(\(target)(\(arguments.joined(separator: ", "))))
                }
            }
            """)
        return [peer]
    }
}
