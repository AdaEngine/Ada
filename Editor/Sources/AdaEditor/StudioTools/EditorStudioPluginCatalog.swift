@_spi(AdaEngine) import AdaEngine

@MainActor
enum EditorStudioPluginCatalog {
    static func make(session: EditorStudioCollectionSession) throws -> UICatalog {
        func text(_ name: String, _ value: String = "") -> UIParameter { .init(name, type: .string, defaultValue: .string(value)) }
        func flag(_ name: String, _ value: Bool = false) -> UIParameter { .init(name, type: .bool, defaultValue: .bool(value)) }
        func number(_ name: String, _ value: Double) -> UIParameter { .init(name, type: .number, defaultValue: .number(value)) }
        func view(
            _ id: String,
            _ parameters: [UIParameter] = [],
            content: UIContentShape = .none,
            actions: [UIActionSignature] = [],
            make: @escaping @MainActor (UIFactoryContext) -> AnyView
        ) -> UINativeViewDescriptor {
            .init(signature: .init(id: id, name: id, parameters: parameters, actions: actions, content: content), makeView: make)
        }
        let trigger = UIActionSignature("press", parameters: [text("value")])
        let changed = UIActionSignature("change")
        let field = UIParameter("value", type: .string, defaultValue: .string(""), isBinding: true)
        let nodes = [
            view("StudioPanel", [text("identifier"), flag("surface"), flag("fillsHeight"), number("padding", 12)], content: .children) {
                AnyView(EditorStudioPluginPanel(context: $0))
            },
            view("StudioScroll", content: .single) { context in
                AnyView(
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 0) { context.content }
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
                    }
                    .frame(minHeight: 0, maxHeight: .infinity)
                    .layoutPriority(10)
                )
            },
            view("StudioText", [text("text"), text("role"), number("lines", 2)]) {
                AnyView(EditorStudioPluginText(context: $0))
            },
            view("StudioStack", [flag("horizontal"), number("spacing", 10)], content: .children) {
                AnyView(EditorStudioPluginStack(context: $0))
            },
            view("StudioSplit", [flag("wide"), flag("expanded"), number("mainWidth", 320), number("sideWidth", 286)], content: .children) {
                AnyView(EditorStudioPluginSplit(context: $0))
            },
            view(
                "ForEach",
                [
                    .init("items", type: .array, defaultValue: .array([])),
                    text("idKey", "id"),
                    number("columns", 0),
                    number("width", 320),
                    number("spacing", 8)
                ],
                content: .single
            ) { context in
                guard context.number("columns") >= 1 else {
                    return AnyView(context.content)
                }
                let spacing = Float(min(28, max(0, context.number("spacing"))))
                return AnyView(
                    Grid(columns: Int(min(24, context.number("columns"))), horizontalSpacing: spacing, verticalSpacing: spacing) {
                        context.content
                    }
                    .frame(width: Float(min(16_384, max(1, context.number("width")))), alignment: .topLeading)
                )
            },
            view(
                "StudioButton",
                [text("title"), text("icon"), text("value"), text("identifier"), flag("primary"), flag("fillsWidth"), flag("enabled", true), flag("focus")],
                actions: [trigger]
            ) {
                AnyView(EditorStudioPluginAction(context: $0))
            },
            view("StudioCard", [text("value"), text("identifier"), flag("selected"), flag("focus")], content: .children, actions: [trigger]) {
                AnyView(EditorStudioPluginCard(context: $0))
            },
            view("StudioInput", [text("title"), text("prompt"), text("identifier"), field], actions: [changed]) {
                AnyView(EditorStudioPluginInput(context: $0))
            },
            view("StudioSelect", [text("title"), text("identifier"), field, .init("options", type: .array)], actions: [changed]) {
                AnyView(EditorStudioPluginSelect(context: $0))
            },
            view("StudioProgress", [number("value", 0)]) { context in
                AnyView(EditorStudioPluginProgress(context: context))
            },
            view("StudioThumbnail", [text("reference"), number("height", 126)]) { [weak session] context in
                AnyView(EditorStudioPluginThumbnail(context: context, thumbnail: session?.thumbnail(context.string("reference")) ?? AnyView(EmptyView())))
            },
            view("StudioModelPreview", [text("reference"), number("height", 246)]) { [weak session] context in
                guard let url = session?.model(context.string("reference")) else {
                    return AnyView(EmptyView())
                }
                return AnyView(
                    EditorStudioModelPreview(file: url, interactive: true, showsTouchControls: EditorStudioToolsPlatform.usesTouchLayout)
                        .frame(height: Float(min(650, max(180, context.number("height"))))).id(url)
                )
            }
        ]
        let common: Set<String> = ["VStack", "HStack", "If", "Grid", "ScrollView", "Divider", "Spacer", "EmptyView"]
        return try UICatalog(views: UICatalog.standard.views.values.filter { common.contains($0.signature.id) } + nodes, modifiers: [])
    }
}

private struct EditorStudioPluginPanel: View {
    let context: UIFactoryContext
    @Environment(\.theme) private var theme

    var body: some View {
        let shape = RoundedRectangleShape(cornerRadius: 6)
        VStack(alignment: .leading, spacing: 10) { context.content }
            .padding(Float(min(32, max(0, context.number("padding")))))
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: context.bool("fillsHeight") ? .infinity : nil, alignment: .topLeading)
            .background(shape.fill(context.bool("surface") ? theme.editorColors.surfaceElevated : .clear))
            .overlay { shape.stroke(context.bool("surface") ? theme.editorColors.border : .clear, lineWidth: 1).allowsHitTesting(false) }
            .accessibilityIdentifier(context.string("identifier"))
    }
}

private struct EditorStudioPluginText: View {
    let context: UIFactoryContext
    @Environment(\.theme) private var theme

    var body: some View {
        let role = context.string("role")
        Text(context.string("text"))
            .font(.system(size: role == "title" ? 16 : 12, weight: role == "title" ? .semibold : .regular))
            .foregroundColor(role == "muted" ? theme.editorColors.muted : theme.editorColors.text)
            .lineLimit(Int(min(12, max(1, context.number("lines")))))
    }
}

private struct EditorStudioPluginStack: View {
    let context: UIFactoryContext

    var body: some View {
        let spacing = Float(min(28, max(0, context.number("spacing"))))
        if context.bool("horizontal") {
            HStack(alignment: .bottom, spacing: spacing) { context.content }
        } else {
            VStack(alignment: .leading, spacing: spacing) { context.content }
        }
    }
}

private struct EditorStudioPluginSplit: View {
    let context: UIFactoryContext

    var body: some View {
        if context.bool("wide"), context.bool("expanded"), context.children.count == 2 {
            HStack(alignment: .top, spacing: 16) {
                context.children[0].view.frame(width: Float(min(16_384, max(1, context.number("mainWidth")))), alignment: .topLeading)
                context.children[1].view.frame(width: Float(min(540, max(180, context.number("sideWidth")))), alignment: .topLeading)
            }
        } else {
            VStack(alignment: .leading, spacing: 0) { context.content }
        }
    }
}

private struct EditorStudioPluginAction: View {
    let context: UIFactoryContext
    @Environment(\.theme) private var theme

    var body: some View {
        EditorAssetGalleryFocus(requested: context.bool("focus")) {
            Button {
                context.perform("press", arguments: ["value": .string(context.string("value"))])
            } label: {
                HStack(spacing: 6) {
                    if !context.string("icon").isEmpty {
                        Text(context.string("icon")).font(AdaEditorMaterialSymbolFont.font(size: 15))
                    }
                    Text(context.string("title")).font(.system(size: 12)).lineLimit(2)
                }
                .frame(
                    minWidth: EditorStudioToolsPlatform.usesTouchLayout ? 28 : 0,
                    maxWidth: context.bool("fillsWidth") ? .infinity : nil
                )
            }
            .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: context.bool("primary")))
            .disabled(!context.bool("enabled"))
            .accessibilityIdentifier(context.string("identifier"))
        }
    }
}

private struct EditorStudioPluginCard: View {
    let context: UIFactoryContext
    @Environment(\.theme) private var theme

    var body: some View {
        EditorAssetGalleryFocus(requested: context.bool("focus")) {
            Button {
                context.perform("press", arguments: ["value": .string(context.string("value"))])
            } label: {
                VStack(alignment: .leading, spacing: 5) { context.content }
                    .padding(6).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(EditorStudioCollectionCardStyle(theme: theme, selected: context.bool("selected")))
            .accessibilityIdentifier(context.string("identifier") + context.string("value"))
        }
    }
}

private struct EditorStudioPluginInput: View {
    let context: UIFactoryContext
    @Environment(\.theme) private var theme

    var body: some View {
        let binding = context.textBinding("value")
        VStack(alignment: .leading, spacing: 5) {
            EditorStudioPluginCaption(text: context.string("title"))
            TextField(context.string("prompt"), text: binding)
                .textFieldStyle(PlainTextFieldStyle())
                .font(.system(size: 12))
                .foregroundColor(theme.editorColors.text)
                .padding(.horizontal, 10)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: EditorStudioToolsPlatform.usesTouchLayout ? 44 : 32)
                .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surface))
                .overlay { RoundedRectangleShape(cornerRadius: 4).stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false) }
                .onChange(of: binding.wrappedValue) { _, _ in context.perform("change") }
                .accessibilityIdentifier(context.string("identifier"))
        }
    }
}

private struct EditorStudioPluginSelect: View {
    let context: UIFactoryContext
    @Environment(\.theme) private var theme

    var body: some View {
        let binding = context.textBinding("value")
        let options = (context.arguments["options"]?.array ?? []).compactMap { item -> ChoicePicker.Option? in
            guard case let .object(fields) = item, let label = fields["label"]?.string, let value = fields["value"]?.string else {
                return nil
            }
            return .init(label: label, value: value)
        }
        VStack(alignment: .leading, spacing: 5) {
            EditorStudioPluginCaption(text: context.string("title"))
            DropDown(selection: binding, options: options, identifier: context.string("identifier")) {
                HStack(spacing: 5) {
                    Text(options.first { $0.value == binding.wrappedValue }?.label ?? "").font(.system(size: 12)).lineLimit(1)
                    Spacer(minLength: 0)
                    Text("\u{E5CF}").font(AdaEditorMaterialSymbolFont.font(size: 14))
                }
                .frame(minWidth: 112)
            }
            .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
            .onChange(of: binding.wrappedValue) { _, _ in context.perform("change") }
        }
    }
}

private struct EditorStudioPluginCaption: View {
    let text: String
    @Environment(\.theme) private var theme
    var body: some View { Text(text).font(.system(size: 11)).foregroundColor(theme.editorColors.muted) }
}

private struct EditorStudioPluginThumbnail: View {
    let context: UIFactoryContext
    let thumbnail: AnyView
    @Environment(\.theme) private var theme

    var body: some View {
        thumbnail.frame(minWidth: 0, maxWidth: .infinity)
            .frame(height: Float(min(350, max(100, context.number("height")))))
            .foregroundColor(theme.editorColors.muted)
            .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.background))
            .allowsHitTesting(false)
    }
}

/// A determinate transfer bar; the adjacent text states the progress.
private struct EditorStudioPluginProgress: View {
    let context: UIFactoryContext
    @Environment(\.theme) private var theme

    var body: some View {
        let fraction = Float(min(1, max(0, context.number("value").isFinite ? context.number("value") : 0)))
        GeometryReader { geometry in
            HStack(spacing: 0) {
                RoundedRectangleShape(cornerRadius: 3).fill(theme.editorColors.blue)
                    .frame(width: max(0, geometry.size.width * fraction), height: 6)
                Spacer(minLength: 0)
            }
            .background(RoundedRectangleShape(cornerRadius: 3).fill(theme.editorColors.border))
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .frame(height: 6)
        .accessibilityIdentifier("studio.plugin.progress.\(Int((fraction * 100).rounded()))")
        .allowsHitTesting(false)
    }
}
