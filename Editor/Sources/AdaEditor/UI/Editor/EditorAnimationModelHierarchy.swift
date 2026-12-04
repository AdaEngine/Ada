@_spi(AdaEngine) import AdaEngine

struct EditorAnimationModelHierarchy: View {
    let workspace: EditorAnimationAssetWorkspace
    let compact: Bool
    @Environment(\.theme) private var theme
    @State private var filter = Filter.all

    private var model: EditorAnimationTimelineModel { workspace.timeline }

    enum Filter: String, CaseIterable {
        case all = "All"
        case bones = "Bones"
        case meshes = "Meshes"
    }

    enum NodeKind: String {
        case bone = "Bone"
        case mesh = "Mesh"
        case node = "Node"

        var glyph: String {
            switch self {
            case .bone: "\u{F897}"
            case .mesh: "\u{E3A5}"
            case .node: "\u{E97A}"
            }
        }

        func color(_ colors: EditorThemeColors) -> Color {
            switch self {
            case .bone: colors.blue
            case .mesh: colors.purple
            case .node: colors.muted
            }
        }
    }

    var body: some View {
        let nodes = model.nodes
        let asset = workspace.preview.asset
        let joints = Set(asset?.skins.flatMap(\.joints) ?? [])
        let bones = Set(nodes.indices.lazy.filter { joints.contains($0) }.map { nodes[$0].id })
        let meshes = Set(nodes.enumerated().compactMap { index, node -> String? in
            guard let asset, asset.nodes.indices.contains(index), asset.nodes[index].meshIndex != nil else {
                return nil
            }
            return node.id
        })
        let matches: Set<String>? = switch filter {
        case .all: nil
        case .bones: bones
        case .meshes: meshes
        }
        let parents = Set(nodes.compactMap(\.parentID))
        let rows = matches.map { ids in model.hierarchyRows { ids.contains($0) } } ?? model.hierarchyRows
        let order = rows.map(\.nodeID)
        VStack(alignment: .leading, spacing: 5) {
            Text(L10n.tr("Model")).font(.system(size: 12, weight: .semibold))
                .frame(minHeight: EditorAnimationModelMetrics.buttonSize)
            TextField(L10n.tr("Filter Nodes"), text: Binding(get: { model.search }, set: { model.search = $0 }))
                .textFieldStyle(EditorAnimationFieldStyle(colors: theme.editorColors, height: max(30, EditorAnimationModelMetrics.buttonSize)))
                .accessibilityIdentifier("AdaEditor.Model.Search")
            filters
            ScrollView(.vertical, showsIndicators: true) {
                if rows.isEmpty {
                    Text(L10n.tr("No matching nodes")).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                        .padding(4)
                } else {
                    let rowHeight = EditorAnimationModelMetrics.rowHeight
                    LazyVStack(rows, id: \.id, alignment: .leading, spacing: 0, estimatedRowHeight: rowHeight, rowHeight: { _ in rowHeight }) { row in
                        let kind: NodeKind = bones.contains(row.nodeID) ? .bone : meshes.contains(row.nodeID) ? .mesh : .node
                        nodeRow(
                            row,
                            kind: kind,
                            hasChildren: parents.contains(row.nodeID),
                            isContext: matches?.contains(row.nodeID) == false,
                            order: order
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityIdentifier("AdaEditor.Model.Tree")
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private var filters: some View {
        if compact {
            EditorEnumField(
                cases: Filter.allCases.map(\.rawValue),
                selection: Binding(get: { filter.rawValue }, set: { filter = Filter(rawValue: $0) ?? .all }),
                accessibilityID: "AdaEditor.Model.Filter"
            ).frame(height: EditorAnimationModelMetrics.buttonSize)
        } else {
            HStack(spacing: 1) {
                ForEach(Filter.allCases, id: \.self) { item in
                    Button { filter = item } label: {
                        Text(L10n.tr(item.rawValue)).font(.system(size: 10)).lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: EditorAnimationModelMetrics.buttonSize)
                    }
                    .buttonStyle(EditorModelFilterButtonStyle(colors: theme.editorColors, selected: filter == item))
                    .accessibilityIdentifier("AdaEditor.Model.Filter.\(item.rawValue)")
                }
            }
            .padding(2)
            .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surfaceElevated))
            .overlay {
                RoundedRectangleShape(cornerRadius: 6).stroke(theme.editorColors.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .accessibilityIdentifier("AdaEditor.Model.Filter")
        }
    }

    private func icon(_ kind: NodeKind) -> some View {
        Text(kind.glyph).font(AdaEditorMaterialSymbolFont.font(size: 13)).foregroundColor(kind.color(theme.editorColors))
    }

    private func nodeRow(_ row: EditorAnimationTimelineModel.Row, kind: NodeKind, hasChildren: Bool, isContext: Bool, order: [String]) -> some View {
        let isFiltered = filter != .all || !model.search.isEmpty
        let isCollapsed = !isFiltered && model.collapsedNodes.contains(row.nodeID)
        return HStack(spacing: 4) {
            if hasChildren {
                Button {
                    if !model.collapsedNodes.insert(row.nodeID).inserted { model.collapsedNodes.remove(row.nodeID) }
                } label: {
                    Text(isCollapsed ? "\u{E5CC}" : "\u{E5CF}").font(AdaEditorMaterialSymbolFont.font(size: 13))
                        .frame(width: EditorAnimationModelMetrics.disclosureWidth, height: EditorAnimationModelMetrics.rowHeight)
                }
                .buttonStyle(DefaultButtonStyle())
                .disabled(isFiltered)
                .accessibilityIdentifier("AdaEditor.Model.Disclosure.\(row.nodeID)")
            } else {
                Color.clear.frame(width: EditorAnimationModelMetrics.disclosureWidth, height: EditorAnimationModelMetrics.rowHeight)
            }
            Button { model.selectNode(row.nodeID) } label: {
                HStack(spacing: 5) {
                    icon(kind)
                    Text(verbatim: row.label).font(.system(size: 11)).lineLimit(1)
                        .foregroundColor(isContext ? theme.editorColors.muted : theme.editorColors.text)
                }.frame(maxWidth: .infinity, minHeight: EditorAnimationModelMetrics.rowHeight, alignment: .leading)
            }
            .buttonStyle(DefaultButtonStyle())
            .overlay { EditorAnimationHierarchyRowInput(model: model, nodeID: row.nodeID, visibleOrder: order) }
            .accessibilityLabel("\(L10n.tr(kind.rawValue)) · \(row.label)")
            .accessibilityIdentifier("AdaEditor.Model.Node.\(row.nodeID)")
        }
        .padding(.leading, Float(min(compact ? 4 : 8, row.depth)) * (compact ? 6 : 9))
        .frame(height: EditorAnimationModelMetrics.rowHeight)
        .foregroundColor(theme.editorColors.text)
        .background(model.selectedNodes.contains(row.nodeID) ? theme.editorColors.blue.opacity(0.18) : Color.clear)
        .contextMenu { Button(L10n.tr("Select Subtree")) { model.selectSubtree(row.nodeID) } }
    }
}

private struct EditorModelFilterButtonStyle: ButtonStyle {
    let colors: EditorThemeColors
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        let focused = configuration.state.contains(.focused)
        let background = selected ? colors.blue.opacity(configuration.isPressed ? 0.30 : 0.18)
            : configuration.isPressed ? colors.border : configuration.isHighlighted ? colors.surface : .clear
        return configuration.label
            .foregroundColor(colors.text)
            .background(RoundedRectangleShape(cornerRadius: 4).fill(background))
            .overlay {
                if focused || selected {
                    RoundedRectangleShape(cornerRadius: 4)
                        .stroke(colors.blue, lineWidth: focused ? 2 : 1)
                        .allowsHitTesting(false)
                }
            }
    }
}
