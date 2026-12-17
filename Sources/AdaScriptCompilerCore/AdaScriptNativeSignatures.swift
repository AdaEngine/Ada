/// Portable native signatures used by the language service and the host linker.
public struct AdaScriptNativeSignature: Sendable {
    public struct Argument: Sendable {
        public let label: String?
        public let type: AdaScriptType
        public let optional: Bool

        init(_ label: String?, _ type: AdaScriptType, optional: Bool = false) {
            self.label = label
            self.type = type
            self.optional = optional
        }
    }

    public let name: String
    public let arguments: [Argument]
    public let content: Bool
    public let snippet: String
    public let version = 1

    private init(_ name: String, _ arguments: [Argument] = [], content: Bool = false, snippet: String? = nil) {
        self.name = name
        self.arguments = arguments
        self.content = content
        self.snippet = snippet ?? (content ? "\(name) {\n    \n}" : "\(name)()")
    }

    public static let controls: [Self] = [
        .init("Text", [.init(nil, .string)], snippet: "Text(\"\")"),
        .init("Image", [.init(nil, .string)], snippet: "Image(\"\")"),
        .init("VStack", [.init("spacing", .float, optional: true)], content: true),
        .init("HStack", [.init("spacing", .float, optional: true)], content: true),
        .init("ZStack", content: true), .init("FreeLayout", content: true),
        .init("Group", content: true), .init("ScrollView", content: true),
        .init("Spacer"), .init("EmptyView"), .init("Divider"),
        .init("Rectangle", [.init("color", .string, optional: true)]),
        .init("Circle", [.init("color", .string, optional: true)]),
        .init("Button", [.init(nil, .string)], content: true, snippet: "Button(\"\") {\n    \n}"),
        .init("List", content: true),
        .init("Section", [.init(nil, .string, optional: true)], content: true),
        .init("ForEach", content: true, snippet: "ForEach(items, id: \\.id) { item in\n    \n}"),
        .init("UI", [.init(nil, .string)], snippet: "UI(\"Panel.ui\")")
    ]

    public static let modifiers: [Self] = [
        .init("padding", [.init(nil, .float, optional: true)]),
        .init("frame", [.init("width", .float, optional: true), .init("height", .float, optional: true)]),
        .init("foregroundColor", [.init(nil, .string)], snippet: "foregroundColor(.white)"),
        .init("background", [.init(nil, .string)], snippet: "background(.white)"),
        .init("opacity", [.init(nil, .float)], snippet: "opacity(1)"),
        .init("fontSize", [.init(nil, .float)], snippet: "fontSize(14)"),
        .init("font", [.init("path", .string), .init("size", .float, optional: true)], snippet: "font(path: \"\", size: 14)")
    ]

    public static func signature(_ name: String, modifier: Bool) -> Self? {
        (modifier ? styles : views)[name]
    }

    private static let styles = Dictionary(uniqueKeysWithValues: modifiers.map { ($0.name, $0) })
    private static let views = Dictionary(uniqueKeysWithValues: controls.map { ($0.name, $0) })

    func validate(_ call: AdaScriptViewProgram.Call, path: String) throws {
        if call.isCollection || name == "UI" || (name == "Group" && call.arguments.first?.label == "subviews") {
            return
        }
        func failure(_ text: String) -> AdaScriptViewBuilderError {
            .init(path: path, line: call.symbol.range.start.line + 1, message: "\(name): \(text)")
        }
        guard call.blocks.count == (content ? 1 : 0), call.blocks.first?.parameters.isEmpty != false else {
            throw failure("Invalid builder")
        }
        var index = 0
        for parameter in arguments {
            guard index < call.arguments.count, call.arguments[index].label == parameter.label else {
                if parameter.optional { continue }
                throw failure("Expected argument \(parameter.label ?? "_")")
            }
            if let type = AdaScriptViewProgram.literalType(call.arguments[index].value), !parameter.type.accepts(type) {
                throw failure("Expected \(parameter.type.displayName), got \(type.displayName)")
            }
            index += 1
        }
        guard index == call.arguments.count else { throw failure("Unexpected argument") }
    }
}
