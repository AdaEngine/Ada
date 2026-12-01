import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

public struct AdaScriptInterfaceMacro: PeerMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in _: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard let protocolDeclaration = declaration.as(ProtocolDeclSyntax.self),
              let arguments = node.arguments?.as(LabeledExprListSyntax.self),
              let id = arguments.first?.expression.as(StringLiteralExprSyntax.self)?.representedLiteralValue,
              !id.isEmpty else { throw Failure.expectedProtocolID }

        let name = protocolDeclaration.name.trimmedDescription
        let isMainActor = protocolDeclaration.attributes.contains { attribute in
            attribute.as(AttributeSyntax.self)?.attributeName.trimmedDescription == "MainActor"
        }
        let members = protocolDeclaration.memberBlock.members
        let functions = members.compactMap { $0.decl.as(FunctionDeclSyntax.self) }
        guard !functions.isEmpty, functions.count == members.count,
              Set(functions.map { $0.name.trimmedDescription }).count == functions.count else {
            throw Failure.unsupportedMember
        }

        let methods = try functions.map(method)
        let visibility = protocolDeclaration.modifiers.contains { $0.name.text == "public" } ? "public " : ""
        let actor = isMainActor ? "@MainActor " : ""
        let schema = methods.map(\.schema).joined(separator: ",\n")
        let implementations = methods.map { actor + visibility + $0.implementation }.joined(separator: "\n")
        return [DeclSyntax(stringLiteral: """
            @MainActor \(visibility)enum \(name)AdaScript {
                \(visibility)static let descriptor = AdaScriptInterfaceDescriptor<Adapter>(
                    contract: .init(id: \(String(reflecting: id)), methods: [\(schema)]),
                    makeAdapter: Adapter.init
                )

                \(visibility)struct Adapter: \(name), Sendable {
                    let invocation: AdaScriptInterfaceInvocation

                    init(_ invocation: AdaScriptInterfaceInvocation) {
                        self.invocation = invocation
                    }

                    \(implementations)
                }
            }
            """)]
    }

    private struct Method {
        let schema: String
        let implementation: String
    }

    private static func method(_ function: FunctionDeclSyntax) throws -> Method {
        let name = function.name.trimmedDescription
        let signature = function.signature
        guard signature.effectSpecifiers?.asyncSpecifier == nil,
              signature.effectSpecifiers?.throwsClause?.throwsSpecifier.text == "throws",
              signature.effectSpecifiers?.throwsClause?.type == nil,
              function.genericParameterClause == nil, function.genericWhereClause == nil,
              function.modifiers.isEmpty else { throw Failure.unsupportedMethod }
        var schemaParameters: [String] = []
        var arguments: [String] = []
        for parameter in signature.parameterClause.parameters {
            let parameterName = (parameter.secondName ?? parameter.firstName).trimmedDescription
            guard parameterName != "_", parameter.ellipsis == nil else { throw Failure.unsupportedMethod }
            let type = try scriptType(parameter.type)
            schemaParameters.append(".init(\(String(reflecting: parameterName)), \(String(reflecting: type)))")
            arguments.append("\(parameterName).adaScriptValue")
        }
        let resultType = signature.returnClause?.type
        let returnsVoid = resultType == nil || resultType?.trimmedDescription == "Void" || resultType?.trimmedDescription == "()"
        let scriptResult = try resultType.flatMap { returnsVoid ? nil : try scriptType($0) }
        let schema = ".init(\(String(reflecting: name)), parameters: [\(schemaParameters.joined(separator: ", "))], "
            + "result: \(scriptResult.map { String(reflecting: $0) } ?? "nil"), isThrowing: true)"
        let call = "invocation.call(\(String(reflecting: name)), arguments: [\(arguments.joined(separator: ", "))])"
        let body = if let resultType, !returnsVoid {
            "return try \(resultType.trimmedDescription)(adaScriptValue: \(call))"
        } else {
            "_ = try \(call)"
        }
        return Method(schema: schema, implementation: "func \(name)\(signature.trimmedDescription) { \(body) }")
    }

    private static func scriptType(_ type: TypeSyntax) throws -> String {
        switch type.trimmedDescription {
        case "Int", "Bool", "String", "Vector2", "Vector3": return type.trimmedDescription
        case "Double", "Float": return "Float"
        default: throw Failure.unsupportedType(type.trimmedDescription)
        }
    }

    private enum Failure: Error, CustomStringConvertible {
        case expectedProtocolID
        case unsupportedMember
        case unsupportedMethod
        case unsupportedType(String)

        var description: String {
            switch self {
            case .expectedProtocolID: "@AdaScriptInterface requires a protocol and a string id"
            case .unsupportedMember: "@AdaScriptInterface supports protocols with uniquely named methods"
            case .unsupportedMethod: "@AdaScriptInterface generates synchronous throwing methods; use a manual descriptor to define a nonthrowing failure policy"
            case let .unsupportedType(type): "Type '\(type)' cannot cross this AdaScript interface"
            }
        }
    }
}
