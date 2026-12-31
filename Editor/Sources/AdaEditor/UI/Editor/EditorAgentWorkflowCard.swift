@_spi(AdaEngine) import AdaEngine

@_spi(Internal) import AdaRender

import Foundation

struct EditorAgentWorkflowGoalStrip: View {
    let record: EditorAgentWorkflowRecord
    var compact = false
    let openGoal: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.editorAgentTextScale) private var textScale

    var body: some View {
        Button(action: openGoal) {
            HStack(spacing: 7) {
                EditorUIDesignerSymbol(code: "\u{E153}", size: 15)
                    .foregroundColor(theme.editorColors.controlInfo)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: L10n.tr("Goal") + " · " + record.proposal.title)
                        .font(.system(size: 12 * textScale, weight: .semibold)).lineLimit(2)
                    if record.status == .running, let steps = record.proposal.steps {
                        let index = (record.reportedStep ?? 1) - 1
                        if steps.indices.contains(index) {
                            let description = record.reportedStep == nil ? steps[index] : L10n.tr("Ada reports") + " · " + steps[index]
                            Text(verbatim: description).font(.system(size: 11 * textScale)).lineLimit(2)
                        }
                    } else if record.status == .blocked || record.status == .interrupted {
                        Text(L10n.tr(record.status.title(for: record.proposal.kind)))
                            .font(.system(size: 11 * textScale)).foregroundColor(theme.editorColors.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                EditorUIDesignerSymbol(code: "\u{E5CC}", size: 14)
                    .foregroundColor(theme.editorColors.controlInfo)
            }
        }
        .buttonStyle(EditorAgentCardButtonStyle(height: EditorAgentControlSize.height(compact: compact), quiet: true))
        .accessibilityLabel(L10n.text("Show goal: \(record.proposal.title)"))
        .accessibilityIdentifier("AdaEditor.Agent.ActiveGoal")
    }
}
struct EditorAgentWorkflowCard: View {
    let record: EditorAgentWorkflowRecord
    let presentation: EditorAgentWorkflowPresentation?
    @Environment(\.theme) private var theme
    @Environment(\.editorAgentTextScale) private var textScale
    @State private var edits = ""
    @State private var editing = false
    @State private var showsPlanDetails = false
    @State private var confirmingImport = false

    private var compact: Bool { presentation?.compact == true }
    private var superseded: Bool { presentation?.supersedes(record) == true }
    private var disabled: Bool { presentation?.isEnabled != true || record.status == .dismissed }
    private var busy: Bool { record.status == .running && record.proposal.kind != .playtest }
    private var height: Float { EditorAgentControlSize.height(compact: compact) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            EditorAgentCardHeader(
                kind: kindTitle,
                title: record.proposal.title,
                icon: kindIcon,
                status: superseded ? "Replaced by a newer plan" : record.proposal.kind == .assets && record.status == .pending ? nil : record.status.title(for: record.proposal.kind),
                statusColor: superseded ? theme.editorColors.muted : stateColor
            )
            if let error = record.error {
                Text(L10n.tr(error))
                    .font(.system(size: 12 * textScale))
                    .foregroundColor(theme.editorColors.controlDestructive)
            }
            if let summary = record.proposal.summary { Text(verbatim: summary).font(.system(size: 13 * textScale)) }
            switch record.proposal.kind {
            case .goal: goal
            case .playtest: playtest
            case .assets: assets
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundColor(theme.editorColors.text)
        .modifier(EditorAgentCardSurface())
        .accessibilityIdentifier("AdaEditor.Agent.Workflow.\(record.proposal.kind.rawValue).\(record.id)")
    }

    private var kindTitle: String {
        switch record.proposal.kind {
        case .goal: "Goal"
        case .playtest: "Playtest"
        case .assets: "Assets"
        }
    }

    private var kindIcon: String {
        switch record.proposal.kind {
        case .goal: "\u{E153}"
        case .playtest: "\u{E037}"
        case .assets: "\u{E3B7}"
        }
    }

    private var stateColor: Color {
        switch record.status {
        case .completed: theme.editorColors.controlPositive
        case .blocked, .interrupted: theme.editorColors.controlDestructive
        case .pending where record.proposal.kind == .goal: theme.editorColors.controlWarning
        case .running: theme.editorColors.controlInfo
        default: theme.editorColors.muted
        }
    }

    private var goal: some View {
        VStack(alignment: .leading, spacing: 8) {
            steps(record.proposal.steps)
            if !(record.proposal.assumptions ?? []).isEmpty || !(record.proposal.outOfScope ?? []).isEmpty {
                divider
                Button {
                    showsPlanDetails.toggle()
                } label: {
                    HStack(spacing: 5) {
                        EditorUIDesignerSymbol(code: showsPlanDetails ? "\u{E5CF}" : "\u{E5CC}", size: 14)
                        Text(L10n.tr(showsPlanDetails ? "Hide plan details" : "Plan details"))
                    }
                }
                .buttonStyle(EditorAgentCardButtonStyle(height: height, quiet: true))
                .accessibilityIdentifier("AdaEditor.Agent.Workflow.PlanDetails")
                if showsPlanDetails {
                    notes(record.proposal.assumptions, title: "Assumptions")
                    notes(record.proposal.outOfScope, title: "Out of scope")
                }
            }
            if editing && !superseded {
                labeledField("Change the plan", text: $edits)
                footer {
                    Button(L10n.tr("Cancel")) { editing = false }
                        .buttonStyle(EditorAgentCardButtonStyle(height: height))
                    button("Request revised plan", primary: true, action: .editPlan(edits))
                }
            } else if !superseded && [.pending, .blocked, .interrupted].contains(record.status) {
                divider
                EditorAgentCardActions(leadingMenu: true) {
                    ContextMenuButton(items: [
                        ContextMenuCommand(title: L10n.tr("Dismiss")) { perform(.dismiss) }
                    ]) {
                        EditorUIDesignerSymbol(code: "\u{E5D4}", size: 16)
                    }
                    .buttonStyle(EditorAgentCardButtonStyle(height: height))
                    .accessibilityLabel(L10n.tr("Plan actions"))
                    .accessibilityIdentifier("AdaEditor.Agent.Workflow.PlanActions")
                    .disabled(disabled)
                    Button(L10n.tr("Edit plan")) { editing = true }
                        .buttonStyle(EditorAgentCardButtonStyle(height: height))
                        .accessibilityIdentifier("AdaEditor.Agent.Workflow.Button.Edit plan")
                        .disabled(disabled)
                    button(record.status == .pending ? "Run plan" : "Resume plan", primary: true, action: .runPlan)
                }
            }
        }
    }

    @ViewBuilder
    private func steps(_ descriptions: [String]?) -> some View {
        ForEach(Array((descriptions ?? []).enumerated()), id: \.offset) { index, step in
            HStack(alignment: .top, spacing: 8) {
                let current = record.status == .running && record.reportedStep == index + 1
                Text(verbatim: String(index + 1))
                    .font(.system(size: 11 * textScale, weight: .semibold))
                    .foregroundColor(current ? theme.editorColors.controlInfo : theme.editorColors.muted)
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surfaceElevated))
                Text(verbatim: step)
                    .lineLimit(nil)
                    .font(.system(size: 13 * textScale))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("AdaEditor.Agent.Workflow.Step.\(index)")
                    .padding(.top, 2)
            }
        }
    }

    private var divider: some View {
        RectangleShape().fill(theme.editorColors.border.opacity(0.65)).frame(height: 1)
    }

    private func footer<Content: View>(@ViewBuilder content: @escaping () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            divider
            EditorAgentCardActions { content() }
        }
    }

    @ViewBuilder
    private var playtest: some View {
        if [.pending, .deferred, .interrupted].contains(record.status) {
            VStack(alignment: .leading, spacing: 10) {
                steps(record.proposal.steps)
                if presentation?.canRunScenario != true || record.proposal.scenario == nil {
                    Text(L10n.tr("Use Play to check this scenario manually."))
                        .font(.system(size: 11 * textScale))
                        .foregroundColor(theme.editorColors.muted)
                        .accessibilityIdentifier("AdaEditor.Agent.Workflow.ManualHint")
                        .padding(.top, 18 * Float(textScale))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        if record.status == .running, record.manualPlayActive == true {
            EditorAgentWorkflowChecklist(record: record, compact: compact, disabled: disabled, perform: perform)
        }
        if !record.assertionResults.isEmpty {
            ForEach(Array(record.assertionResults.enumerated()), id: \.offset) { _, result in
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: result.title).font(.system(size: 12 * textScale, weight: .semibold))
                    Text(verbatim: result.checkpoint).font(.system(size: 11 * textScale)).foregroundColor(theme.editorColors.muted)
                    Text(L10n.tr(result.outcome.title))
                        .font(.system(size: 11 * textScale))
                        .foregroundColor(result.outcome == .failed ? theme.editorColors.controlDestructive : theme.editorColors.controlInfo)
                    Text(L10n.text("Expected \(text(result.expected))")).font(.system(size: 11 * textScale))
                    if let actual = result.actual { Text(L10n.text("Observed \(text(actual))")).font(.system(size: 11 * textScale)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        if record.status == .completed, record.assertionResults.isEmpty {
            ForEach(Array((record.proposal.steps ?? []).enumerated()), id: \.offset) { index, step in
                Text(verbatim: step + " · " + L10n.tr((record.manualResults[index] ?? .unchecked).title))
                    .font(.system(size: 12 * textScale))
            }
        }
        if record.status == .completed, let revision = record.revision {
            Text(L10n.text("Tested revision \(String(revision.prefix(12)))"))
                .font(.system(size: 11 * textScale)).foregroundColor(theme.editorColors.muted)
        }
        if [.pending, .deferred, .interrupted].contains(record.status) {
            footer {
                if record.status != .deferred { button("Later", action: .deferPlaytest) }
                if presentation?.canRunScenario == true, record.proposal.scenario != nil {
                    button("Let Ada test", action: .runScenario)
                }
                button(record.status == .deferred ? "Resume playtest" : "Play myself", primary: true, action: .manualPlay)
            }
        }
        if record.status == .running, presentation?.canRunScenario == true,
            record.proposal.scenario != nil, record.manualPlayActive != true {
            button("Stop", action: .cancel)
        }
    }

    @ViewBuilder
    private var assets: some View {
        if record.status == .completed {
            Text(L10n.tr("Imported files")).font(.system(size: 12 * textScale, weight: .semibold))
            ForEach(record.importedPaths, id: \.self) { path in
                Text(verbatim: path).font(.system(size: 12 * textScale))
            }
            if let receipt = record.importReceipt {
                ForEach(Array(receipt.enumerated()), id: \.offset) { _, choice in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: choice.role + " · " + choice.title).font(.system(size: 12 * textScale, weight: .semibold))
                        if choice.primary { Text(L10n.tr("Primary asset")).font(.system(size: 11 * textScale)) }
                        if !choice.note.isEmpty { Text(verbatim: choice.note).font(.system(size: 11 * textScale)) }
                    }
                }
            }
            if record.importedFolder != nil { button("Undo import", action: .undoImport) }
        } else {
            if !confirmingImport || busy {
                ForEach(Array(record.assetGroups.enumerated()), id: \.offset) { index, group in
                    if let roles = record.proposal.roles, roles.indices.contains(index) {
                        EditorAgentWorkflowAssetGroup(
                            group: group,
                            title: roles[index].title,
                            needsPrimary: roles[index].needsPrimary == true,
                            index: index,
                            compact: compact,
                            disabled: disabled || busy,
                            perform: perform
                        )
                    }
                }
            }
            if let asset = record.activeAsset {
                Text(verbatim: asset).font(.system(size: 12 * textScale, weight: .semibold))
                if let bytes = record.receivedBytes {
                    let received = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                    if let total = record.totalBytes {
                        let size = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
                        Text(verbatim: received + " / " + size).font(.system(size: 11 * textScale))
                    } else {
                        Text(verbatim: received).font(.system(size: 11 * textScale))
                    }
                }
            }
            if busy {
                button("Cancel", action: .cancel)
            } else {
                Text(L10n.text("Selected \(Set(record.selectedAssetIDs).count)")).font(.system(size: 12 * textScale))
                if confirmingImport {
                    Text(L10n.tr("Confirm import")).font(.system(size: 13 * textScale, weight: .semibold))
                    ForEach(
                        Array(record.assetGroups.filter { !$0.skipped }.compactMap(\.assets).flatMap { $0.filter(\.selected) }.enumerated()),
                        id: \.offset
                    ) { _, asset in
                        let size = asset.bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
                        Text(verbatim: [asset.title, asset.license, size].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 12 * textScale))
                    }
                    footer {
                        Button(L10n.tr("Cancel")) { confirmingImport = false }
                            .buttonStyle(EditorAgentCardButtonStyle(height: height))
                        Button(L10n.tr("Import selected assets")) {
                            confirmingImport = false
                            perform(.importSelection)
                        }
                        .buttonStyle(EditorAgentCardButtonStyle(height: height, prominent: true))
                        .disabled(disabled || !record.canImportSelection)
                    }
                } else {
                    footer {
                        Button(L10n.tr("Review import")) { confirmingImport = true }
                            .buttonStyle(EditorAgentCardButtonStyle(height: height, prominent: true))
                            .disabled(disabled || !record.canImportSelection)
                    }
                }
            }
        }
    }

    private func perform(_ action: EditorAgentWorkflowAction) { presentation?.perform(record.id, action) }

    private func button(_ label: String, primary: Bool = false, action: EditorAgentWorkflowAction) -> some View {
        Button(L10n.tr(label)) { perform(action) }
            .buttonStyle(EditorAgentCardButtonStyle(height: height, prominent: primary))
            .disabled(disabled)
            .accessibilityIdentifier("AdaEditor.Agent.Workflow.Button.\(label)")
    }

    private func labeledField(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L10n.tr(label)).font(.system(size: 11 * textScale))
            TextField(L10n.tr(label), text: text)
                .textFieldStyle(EditorAgentA2UIFieldStyle(minimumHeight: height))
        }
    }

    @ViewBuilder
    private func notes(_ notes: [String]?, title: String) -> some View {
        if let notes, !notes.isEmpty {
            Text(L10n.tr(title)).font(.system(size: 11 * textScale, weight: .semibold))
            ForEach(Array(notes.enumerated()), id: \.offset) { _, entry in
                Text(verbatim: entry).font(.system(size: 12 * textScale)).foregroundColor(theme.editorColors.muted)
            }
        }
    }

    private func text(_ value: EditorCloudValue) -> String {
        if let string = value.string {
            return string
        }
        guard let data = try? JSONEncoder().encode(value) else {
            return ""
        }
        return String(data: data, encoding: .utf8) ?? ""
    }
}
struct EditorAgentGuidedPlayPanel: View {
    let record: EditorAgentWorkflowRecord
    let presentation: EditorAgentWorkflowPresentation
    @Environment(\.theme) private var theme
    @Environment(\.editorAgentTextScale) private var textScale
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(L10n.tr(expanded ? "Hide playtest checklist" : "Show playtest checklist")) { expanded.toggle() }
                .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, bordered: true, height: EditorAgentControlSize.height(compact: presentation.compact)))
            if expanded {
                ScrollView {
                    EditorAgentWorkflowChecklist(record: record, compact: presentation.compact, disabled: !presentation.isEnabled) {
                        presentation.perform(record.id, $0)
                    }
                }
                .frame(maxHeight: presentation.compact ? 156 : 180)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundColor(theme.editorColors.text)
        .background(theme.editorColors.surfaceElevated)
        .accessibilityIdentifier("AdaEditor.Agent.GuidedPlay")
    }
}
private struct EditorAgentWorkflowChecklist: View {
    let record: EditorAgentWorkflowRecord
    let compact: Bool
    let disabled: Bool
    let perform: (EditorAgentWorkflowAction) -> Void
    @Environment(\.theme) private var theme
    @Environment(\.editorAgentTextScale) private var textScale

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(L10n.tr("Manual playtest results")).font(.system(size: 12 * textScale, weight: .semibold))
            ForEach(Array((record.proposal.steps ?? []).enumerated()), id: \.offset) { index, step in
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: step).lineLimit(nil).font(.system(size: 12 * textScale))
                        .fixedSize(horizontal: false, vertical: true)
                    EditorEnumField(
                        cases: EditorAgentWorkflowRecord.ManualResult.allCases.map(\.rawValue),
                        selection: Binding(
                            get: { (record.manualResults[index] ?? .unchecked).rawValue },
                            set: { if let result = EditorAgentWorkflowRecord.ManualResult(rawValue: $0) { perform(.manualResult(index, result)) } }
                        ),
                        accessibilityID: "AdaEditor.Agent.ManualCheck.\(index)",
                        labels: Dictionary(uniqueKeysWithValues: EditorAgentWorkflowRecord.ManualResult.allCases.map { ($0.rawValue, $0.title) }),
                        minimumHeight: EditorAgentControlSize.height(compact: compact)
                    )
                    .accessibilityLabel(step)
                    .disabled(disabled)
                }
            }
            EditorAgentCardActions {
                Button(L10n.tr("Later")) { perform(.deferPlaytest) }
                    .buttonStyle(EditorAgentCardButtonStyle(height: EditorAgentControlSize.height(compact: compact)))
                    .disabled(disabled)
                Button(L10n.tr("Record playtest")) { perform(.saveFeedback) }
                    .buttonStyle(EditorAgentCardButtonStyle(height: EditorAgentControlSize.height(compact: compact), prominent: true))
                    .disabled(disabled)
            }
        }
    }
}
private struct EditorAgentWorkflowAssetGroup: View {
    let group: EditorAgentWorkflowRecord.AssetGroup
    let title: String
    let needsPrimary: Bool
    let index: Int
    let compact: Bool
    let disabled: Bool
    let perform: (EditorAgentWorkflowAction) -> Void
    @Environment(\.theme) private var theme
    @Environment(\.editorAgentTextScale) private var textScale
    @State private var query = ""
    @State private var refining = false

    private var height: Float { EditorAgentControlSize.height(compact: compact) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: title).font(.system(size: 12 * textScale, weight: .semibold))
            if group.skipped {
                Text(L10n.tr("Role skipped")).font(.system(size: 11 * textScale)).foregroundColor(theme.editorColors.muted)
            } else if let assets = group.assets {
                if assets.isEmpty { Text(L10n.tr("No verified Store matches")).font(.system(size: 12 * textScale)) }
                ForEach(assets) { asset in
                    EditorAgentWorkflowAssetRow(asset: asset, role: index, compact: compact, disabled: disabled, perform: perform)
                }
                if needsPrimary {
                    primaryPicker(assets.filter(\.selected))
                }
            }
            if refining {
                Text(L10n.tr("Store search")).font(.system(size: 11 * textScale))
                TextField(L10n.tr("Store search"), text: $query)
                    .textFieldStyle(EditorAgentA2UIFieldStyle(minimumHeight: height))
            }
            if refining || (group.assets == nil && !group.skipped) {
                Button(L10n.tr("Search Store")) {
                    perform(.search(index, refining ? query : group.query))
                    refining = false
                }
                .buttonStyle(EditorAgentCardButtonStyle(height: height))
                .disabled(disabled)
            }
            ContextMenuButton(items: roleActions) {
                EditorUIDesignerSymbol(code: "\u{E5D4}", size: 16)
            }
            .buttonStyle(EditorAgentCardButtonStyle(height: height, quiet: true))
            .accessibilityLabel(L10n.tr("Asset role actions"))
            .disabled(disabled)
        }
    }

    private var roleActions: [ContextMenuCommand] {
        if group.skipped {
            return [ContextMenuCommand(title: L10n.tr("Restore role")) { perform(.skipRole(index)) }]
        }
        return [
            ContextMenuCommand(title: L10n.tr("Refine search")) {
                query = group.query
                refining = true
            },
            ContextMenuCommand(title: L10n.tr("Skip role")) {
                refining = false
                perform(.skipRole(index))
            }
        ]
    }

    @ViewBuilder
    private func primaryPicker(_ selected: [EditorAgentWorkflowRecord.Asset]) -> some View {
        if !selected.isEmpty {
            Text(L10n.tr("Primary asset")).font(.system(size: 11 * textScale))
            EditorEnumField(
                cases: [""] + selected.map { $0.id.uuidString },
                selection: Binding(
                    get: { group.primary?.uuidString ?? "" },
                    set: {
                        if let id = UUID(uuidString: $0) { perform(.primary(index, id)) }
                    }
                ),
                labels: Dictionary(uniqueKeysWithValues: [("", L10n.tr("Choose a primary asset"))] + selected.map { ($0.id.uuidString, $0.title) }),
                localizesValues: false,
                minimumHeight: height
            )
            .accessibilityLabel(L10n.tr("Primary asset"))
            .disabled(disabled)
        }
    }
}
private struct EditorAgentWorkflowAssetRow: View {
    let asset: EditorAgentWorkflowRecord.Asset
    let role: Int
    let compact: Bool
    let disabled: Bool
    let perform: (EditorAgentWorkflowAction) -> Void
    @Environment(\.theme) private var theme
    @Environment(\.editorAgentTextScale) private var textScale
    @State private var image: Image?
    @State private var preview = false
    @State private var editingNote = false
    @State private var noteDraft = ""
    @State private var previewFailed = false

    private var height: Float { EditorAgentControlSize.height(compact: compact) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Toggle(isOn: Binding(get: { asset.selected }, set: { perform(.select(role, asset.id, $0)) })) {
                    HStack(spacing: 8) {
                        thumbnail
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: asset.title).lineLimit(nil).font(.system(size: 12 * textScale, weight: .semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            Text(verbatim: metadata).lineLimit(nil).font(.system(size: 11 * textScale))
                                .foregroundColor(theme.editorColors.muted)
                                .fixedSize(horizontal: false, vertical: true)
                            if compact, let bytes = asset.bytes {
                                Text(verbatim: ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                                    .font(.system(size: 11 * textScale))
                                    .foregroundColor(theme.editorColors.muted)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .accessibilityLabel(asset.title)
                .toggleStyle(EditorAgentWorkflowAssetChoiceStyle(height: height))
                .disabled(disabled)
                if asset.artworkID != nil {
                    Button {
                        preview.toggle()
                    } label: {
                        EditorUIDesignerSymbol(code: "\u{E8F4}", size: 16)
                    }
                    .buttonStyle(EditorAgentCardButtonStyle(height: height, quiet: true))
                    .accessibilityLabel(L10n.tr(preview ? "Hide preview" : "Preview"))
                }
                ContextMenuButton(items: assetActions) {
                    EditorUIDesignerSymbol(code: "\u{E5D4}", size: 16)
                }
                .buttonStyle(EditorAgentCardButtonStyle(height: height, quiet: true))
                .accessibilityLabel(L10n.tr("Asset actions"))
            }
            if preview {
                if let image {
                    image.resizable().scaledToFit().frame(maxHeight: 140)
                } else {
                    Text(L10n.tr(previewFailed ? "Preview unavailable" : "Loading preview…")).font(.system(size: 11 * textScale))
                }
            }
            if editingNote {
                Text(L10n.tr("Asset note")).font(.system(size: 11 * textScale))
                TextField(L10n.tr("Asset note"), text: $noteDraft)
                    .textFieldStyle(EditorAgentA2UIFieldStyle(minimumHeight: height))
                EditorAgentCardActions {
                    Button(L10n.tr("Cancel")) { editingNote = false }
                        .buttonStyle(EditorAgentCardButtonStyle(height: height))
                    Button(L10n.tr("Save note")) {
                        perform(.note(role, asset.id, noteDraft))
                        editingNote = false
                    }
                    .buttonStyle(EditorAgentCardButtonStyle(height: height, prominent: true))
                    .disabled(disabled || noteDraft.utf8.count > 360)
                }
            } else if !asset.note.isEmpty {
                Text(verbatim: asset.note).font(.system(size: 11 * textScale)).foregroundColor(theme.editorColors.muted)
            }
        }
        .padding(6)
        .background(RoundedRectangleShape(cornerRadius: 6).fill(asset.selected ? theme.editorColors.blue.opacity(0.13) : theme.editorColors.background))
        .overlay {
            RoundedRectangleShape(cornerRadius: 6)
                .stroke(asset.selected ? theme.editorColors.blue : theme.editorColors.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .task { await loadPreview() }
        .id(asset.artworkID)
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let image {
            image.resizable().scaledToFit().frame(width: 40, height: 40)
        } else {
            EditorUIDesignerSymbol(code: "\u{E3F4}", size: 17)
                .foregroundColor(theme.editorColors.muted)
                .frame(width: 40, height: 40)
                .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surfaceElevated))
        }
    }

    private var assetActions: [ContextMenuCommand] {
        let note = ContextMenuCommand(title: L10n.tr("Note"), isEnabled: !disabled) {
            noteDraft = asset.note
            editingNote = true
        }
        guard let listing = asset.listing else {
            return [note]
        }
        let openListing = ContextMenuCommand(title: L10n.tr("Open Store listing")) {
            Application.shared?.openURL(listing)
        }
        return [note, openListing]
    }

    private var metadata: String {
        let bytes = compact ? nil : asset.bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
        return [asset.author, asset.license, bytes].compactMap { $0 }.joined(separator: " · ")
    }

    @MainActor private func loadPreview() async {
        image = nil
        previewFailed = false
        guard let id = asset.artworkID else {
            return
        }
        do {
            let bytes = try await EditorAssetStoreClient().artwork(id: id)
            guard !Task.isCancelled, try Image.decodedImportByteCount(from: bytes) <= 2_560 * 2_560 * 4 else {
                previewFailed = true
                return
            }
            image = try Image.decode(from: bytes)
        } catch { if !Task.isCancelled { previewFailed = true } }
    }
}
private struct EditorAgentWorkflowAssetChoiceStyle: ToggleStyle {
    let height: Float
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        let selected = configuration.isOn.wrappedValue
        Button {
            configuration.isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 5) {
                EditorUIDesignerSymbol(code: selected ? "\u{E834}" : "\u{E835}", size: 18)
                    .foregroundColor(selected ? theme.editorColors.controlInfo : theme.editorColors.muted)
                configuration.label
            }
        }
        .buttonStyle(EditorAgentCardButtonStyle(height: height, quiet: true))
    }
}
extension EditorAgentWorkflowRecord.Status {
    func title(for kind: EditorAgentWorkflowProposal.Kind) -> String {
        switch self {
        case .pending: kind == .goal ? "Needs approval" : "Ready"
        case .running: "Working"
        case .completed: kind == .goal ? "Build verified" : "Completed"
        case .blocked: "Needs attention"
        case .deferred: "Deferred"
        case .interrupted: "Interrupted"
        case .dismissed: "Dismissed"
        }
    }
}
private extension EditorAgentWorkflowRecord.ManualResult {
    var title: String {
        switch self {
        case .unchecked: "Unchecked"
        case .works: "Works"
        case .issue: "Issue"
        }
    }
}
private extension EditorAgentWorkflowRecord.AssertionResult.Outcome {
    var title: String {
        switch self {
        case .passed: "Passed"
        case .failed: "Failed"
        case .unverified: "Unverified"
        }
    }
}
