import AdaScriptCompilerCore
import AdaUI

/// Exports a compiled Swift view as a host-registered native control.
@attached(peer, names: suffixed(AdaScript))
public macro AdaScriptView() = #externalMacro(module: "AdaEngineMacros", type: "AdaScriptViewMacro")

/// A linked native control. Labels and symbol names are resolved before constructing its view.
@MainActor
public struct NativeViewFactory {
    public struct Parameter: Sendable {
        public let label: String?
        public let type: AdaScriptType
        public let fallback: UIValue?

        public init(_ label: String?, _ type: AdaScriptType, default fallback: UIValue? = nil) {
            self.label = label
            self.type = type
            self.fallback = fallback
        }
    }

    /// Signature of a trailing closure, in declaration order.
    public struct Slot: Sendable {
        public let label: String
        public let parameters: [AdaScriptType]

        public init(_ label: String, parameters: [AdaScriptType] = []) {
            self.label = label
            self.parameters = parameters
        }
    }

    public typealias Content = @MainActor ([UIValue]) -> AnyView
    public let name: String
    public let parameters: [Parameter]
    public var acceptsContent: Bool { !slots.isEmpty }
    public let slots: [Slot]
    enum Implementation {
        case simple(@MainActor ([UIValue], AnyView) throws -> AnyView)
        case composite(@MainActor ([UIValue], [Content]) throws -> AnyView)
    }

    let implementation: Implementation

    func make(_ values: [UIValue], _ view: AnyView) throws -> AnyView {
        guard case let .simple(make) = implementation else {
            throw UIDiagnostic("A modifier cannot require named builders")
        }
        return try make(values, view)
    }

    public init(
        _ name: String,
        parameters: [Parameter] = [],
        slots: [Slot],
        construct: @escaping @MainActor ([UIValue], [Content]) throws -> AnyView
    ) {
        self.name = name
        self.parameters = parameters
        self.slots = slots
        self.implementation = .composite(construct)
    }

    public init(
        _ name: String,
        parameters: [Parameter] = [],
        acceptsContent: Bool = false,
        make: @escaping @MainActor ([UIValue], AnyView) throws -> AnyView
    ) {
        self.name = name
        self.parameters = parameters
        self.slots = acceptsContent ? [Slot("content")] : []
        self.implementation = .simple(make)
    }
}

/// Frozen for one host generation. Only the linker consults the name index.
@MainActor
public struct NativeViewRegistry {
    let resources: UISceneResources?
    let catalog: UICatalog
    let controls: [String: NativeViewFactory]
    let modifiers: [String: NativeViewFactory]

    public init(catalog: UICatalog = .standard, exports: [NativeViewFactory] = [], resources: UISceneResources? = nil) throws {
        var index: [String: NativeViewFactory] = [:]
        self.catalog = catalog
        self.resources = resources
        let builtins = try Self.builtins(resources: resources).filter {
            try Self.supports($0, modifier: false, version: catalog.views[$0.name]?.signature.version)
        }
        for descriptor in builtins + exports {
            guard !descriptor.name.isEmpty, index[descriptor.name] == nil else {
                throw UIDiagnostic("Invalid or duplicate native view '\(descriptor.name)'")
            }
            index[descriptor.name] = descriptor
        }
        controls = index
        let styles = try Self.styles(resources: resources).filter {
            try Self.supports($0, modifier: true, version: catalog.modifiers[$0.name]?.signature.version)
        }
        modifiers = Dictionary(uniqueKeysWithValues: styles.map { ($0.name, $0) })
    }

    private static func supports(_ factory: NativeViewFactory, modifier: Bool, version: Int?) throws -> Bool {
        guard let signature = AdaScriptNativeSignature.signature(factory.name, modifier: modifier),
            signature.content == factory.acceptsContent, signature.arguments.count == factory.parameters.count,
            zip(signature.arguments, factory.parameters).allSatisfy({ argument, parameter in
                argument.label == parameter.label && argument.type == parameter.type && argument.optional == (parameter.fallback != nil)
            }) else {
            throw UIDiagnostic("Incompatible AdaUI factory signature for '\(factory.name)'")
        }
        return version == signature.version
    }

    private static func builtins(resources: UISceneResources?) -> [NativeViewFactory] {
        let stack: [NativeViewFactory.Parameter] = [.init("spacing", .float, default: .null)]
        let color: [NativeViewFactory.Parameter] = [.init("color", .string, default: .string("white"))]
        return [
            .init("Rectangle", parameters: color) { values, _ in
                AnyView(RectangleShape().fill(try UIFactoryContext.color(from: values[0].string ?? "")))
            },
            .init("Circle", parameters: color) { values, _ in
                AnyView(Circle().fill(try UIFactoryContext.color(from: values[0].string ?? "")))
            },
            .init("Image", parameters: [.init(nil, .string)]) { values, _ in
                guard let resources, let path = values[0].string else { throw UIDiagnostic("Missing image resource context") }
                return AnyView(try resources.image(path))
            },
            .init("VStack", parameters: stack, acceptsContent: true) { values, content in
                AnyView(VStack(spacing: values[0].number.map(Float.init)) { content })
            },
            .init("HStack", parameters: stack, acceptsContent: true) { values, content in
                AnyView(HStack(spacing: values[0].number.map(Float.init)) { content })
            },
            .init("ZStack", acceptsContent: true) { _, content in AnyView(ZStack { content }) },
            .init("Group", acceptsContent: true) { _, content in content },
            .init("FreeLayout", acceptsContent: true) { _, content in AnyView(FreeLayout { content }) },
            .init("ScrollView", acceptsContent: true) { _, content in AnyView(ScrollView { content }) },
            .init("Text", parameters: [.init(nil, .string)]) { values, _ in
                guard let text = values[0].string else { throw UIDiagnostic("Text requires a string") }
                return AnyView(Text(text))
            },
            .init("Divider") { _, _ in AnyView(Divider()) },
            .init("Spacer") { _, _ in AnyView(Spacer()) },
            .init("EmptyView") { _, _ in AnyView(EmptyView()) }
        ]
    }

    private static func styles(resources: UISceneResources?) -> [NativeViewFactory] {
        [
            .init("font", parameters: [.init("path", .string), .init("size", .float, default: .number(14))]) { values, content in
                guard let resources, let path = values[0].string else { throw UIDiagnostic("Missing font resources") }
                return AnyView(content.font(try resources.font(path, size: values[1].finiteNumber())))
            },
            .init("padding", parameters: [.init(nil, .float, default: .number(8))]) { values, content in
                AnyView(content.padding(Float(try values[0].finiteNumber())))
            },
            .init("opacity", parameters: [.init(nil, .float)]) { values, content in
                AnyView(content.opacity(Float(try values[0].finiteNumber())))
            },
            .init("fontSize", parameters: [.init(nil, .float)]) { values, content in
                AnyView(content.fontSize(try values[0].finiteNumber()))
            },
            .init("frame", parameters: [.init("width", .float, default: .null), .init("height", .float, default: .null)]) { values, content in
                AnyView(content.frame(width: values[0].number.map(Float.init), height: values[1].number.map(Float.init)))
            },
            .init("foregroundColor", parameters: [.init(nil, .string)]) { values, content in
                AnyView(content.foregroundColor(try UIFactoryContext.color(from: values[0].string ?? "")))
            },
            .init("background", parameters: [.init(nil, .string)]) { values, content in
                AnyView(content.background(try UIFactoryContext.color(from: values[0].string ?? "")))
            }
        ]
    }
}

extension UIValue {
    func finiteNumber() throws -> Double {
        guard let number, Float(number).isFinite else { throw UIDiagnostic("Expected a finite UI number") }
        return number
    }
}
