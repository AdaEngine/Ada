import SwiftParser
import SwiftSyntax

struct EditorReferenceGroup: Equatable, Sendable {
    let name: String
    let declaration: EditorSourceRange
    let locations: [EditorSourceReference]
}

struct EditorSourceBuffer: Equatable, Sendable {
    let path: String
    let content: String
    let isDirty: Bool
}

struct EditorSwiftReferenceDeclaration {
    let name: String
    let range: EditorSourceRange
    let isLocal: Bool

    static func tokenRange(startingAt position: EditorSourceLocation, in line: String) -> EditorSourceRange? {
        guard let start = line.index(line.startIndex, offsetBy: position.character, limitedBy: line.endIndex) else { return nil }
        let offset = line[..<start].utf8.count
        let tree = Parser.parse(source: line)
        guard let token = tree.tokens(viewMode: .sourceAccurate).first(where: {
            $0.positionAfterSkippingLeadingTrivia.utf8Offset == offset && !$0.text.isEmpty
        }) else { return nil }
        return EditorSourceRange(
            start: position, end: EditorSourceLocation(line: position.line, character: position.character + token.text.count)
        )
    }

    static func parse(_ source: String) -> [Self] {
        let tree = Parser.parse(source: source)
        let visitor = DeclarationVisitor(tree: tree, source: source)
        visitor.walk(tree)
        return visitor.declarations
    }

    private final class DeclarationVisitor: SyntaxVisitor {
        let converter: SourceLocationConverter
        let lines: [String]
        var declarations: [EditorSwiftReferenceDeclaration] = []

        init(tree: SourceFileSyntax, source: String) {
            converter = SourceLocationConverter(fileName: "", tree: tree)
            lines = EditorSourceLines.split(source)
            super.init(viewMode: .sourceAccurate)
        }

        override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
            if !node.hasError { add(node.name, isLocal: Self.isLocal(Syntax(node))) }
            return .visitChildren
        }

        override func visit(_ node: VariableDeclSyntax) -> SyntaxVisitorContinueKind {
            if !node.hasError {
                let isLocal = Self.isLocal(Syntax(node))
                for binding in node.bindings {
                    add(binding.pattern, isLocal: isLocal)
                }
            }
            return .visitChildren
        }

        override func visit(_ node: OptionalBindingConditionSyntax) -> SyntaxVisitorContinueKind {
            if !node.hasError { add(node.pattern, isLocal: true) }
            return .visitChildren
        }

        override func visit(_ node: ForStmtSyntax) -> SyntaxVisitorContinueKind {
            if !node.pattern.hasError { add(node.pattern, isLocal: true) }
            return .visitChildren
        }

        private func add(_ pattern: PatternSyntax, isLocal: Bool) {
            if let identifier = pattern.as(IdentifierPatternSyntax.self) {
                add(identifier.identifier, isLocal: isLocal)
            } else if let tuple = pattern.as(TuplePatternSyntax.self) {
                for element in tuple.elements {
                    add(element.pattern, isLocal: isLocal)
                }
            }
        }

        private func add(_ token: TokenSyntax, isLocal: Bool) {
            let location = converter.location(for: token.positionAfterSkippingLeadingTrivia)
            let lineIndex = location.line - 1
            guard lines.indices.contains(lineIndex) else { return }
            let line = lines[lineIndex]
            guard let byte = line.utf8.index(line.utf8.startIndex, offsetBy: location.column - 1, limitedBy: line.utf8.endIndex),
                let index = String.Index(byte, within: line) else { return }
            let column = line.distance(from: line.startIndex, to: index)
            declarations.append(EditorSwiftReferenceDeclaration(
                name: token.text,
                range: EditorSourceRange(
                    start: EditorSourceLocation(line: lineIndex, character: column),
                    end: EditorSourceLocation(line: lineIndex, character: column + token.text.count)
                ),
                isLocal: isLocal
            ))
        }

        private static func isLocal(_ declaration: Syntax) -> Bool {
            var ancestor = declaration.parent
            while let node = ancestor {
                if node.is(CodeBlockSyntax.self) || node.is(ClosureExprSyntax.self) { return true }
                if node.is(MemberBlockSyntax.self) || node.is(SourceFileSyntax.self) { return false }
                ancestor = node.parent
            }
            return false
        }
    }
}
