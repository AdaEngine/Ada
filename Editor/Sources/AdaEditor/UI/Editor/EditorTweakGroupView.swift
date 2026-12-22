@_spi(AdaEngine) import AdaEngine
import Foundation

/// One tweak file: its controls, or why they cannot be used.
struct EditorTweakGroupView: View {
    let model: EditorTweaksViewModel
    let file: EditorTweakStore.File
    let isNarrow: Bool
    let onAskAgent: (String) -> Void
    let onOpenScene: (String) -> Void

    @Environment(\.theme) private var theme
    @State private var showsActions = false
    @State private var confirmsRemoval = false
    @State private var removingControl: String?

    private var identifier: String { "AdaEditor.Tweaks.\(file.name)" }
    private var path: String { "Tweaks/\(file.name).tweak" }

    /// One summary can head the group only when every control changes the same objects.
    static func sharesTargets(_ bindings: [EditorTweakBinding]) -> Bool {
        guard let first = bindings.first else {
            return false
        }
        return bindings.allSatisfy { binding in
            if case .broken = binding.state {
                return false
            }
            return binding.targets == first.targets && binding.typeName == first.typeName
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Above the rows below it, so the button's tooltip stays readable.
            header.zIndex(1)
            if confirmsRemoval {
                removalConfirmation
            } else if showsActions {
                actions
            }
            if let group = file.group {
                if model.sceneDocument(for: group) == nil {
                    otherScene(group)
                } else {
                    controls(group)
                }
            } else if let problem = file.problem {
                unreadable(problem)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier(identifier)
    }

    private var header: some View {
        HStack(spacing: 6) {
            if file.group == nil {
                Text("\u{E000}").font(AdaEditorMaterialSymbolFont.font(size: 15)).foregroundColor(theme.editorColors.danger)
            }
            Text(verbatim: file.group?.title ?? "\(file.name).tweak")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(theme.editorColors.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            EditorTweakIconButton(icon: "\u{E5D4}", title: L10n.tr("Group actions"), identifier: "\(identifier).Actions") {
                showsActions.toggle()
                confirmsRemoval = false
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 6) {
            if file.group != nil {
                button(L10n.tr("Change with agent"), "\(identifier).Change") {
                    onAskAgent(L10n.text("Change the tweak group in \(path): "))
                }
            }
            button(L10n.tr("Remove"), "\(identifier).Remove") {
                confirmsRemoval = true
            }
        }
    }

    private var removalConfirmation: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.text("Remove \(path)? Scene values stay as they are."))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.text)
            HStack(spacing: 6) {
                button(L10n.tr("Cancel"), "\(identifier).CancelRemove") {
                    confirmsRemoval = false
                    showsActions = false
                }
                button(L10n.tr("Remove"), "\(identifier).ConfirmRemove") {
                    model.remove(name: file.name)
                }
            }
        }
    }

    private func otherScene(_ group: EditorTweakGroup) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: group.scene).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
            if model.isSceneMissing(group) {
                Text(L10n.text("The scene file is missing.")).font(.system(size: 11)).foregroundColor(theme.editorColors.danger)
                fixButton(EditorTweakProblem("The scene file is missing."), identifier: "\(identifier).Fix")
            } else {
                button(L10n.tr("Open Scene"), "\(identifier).OpenScene") {
                    onOpenScene(group.scene)
                }
            }
        }
    }

    private func unreadable(_ problem: EditorTweakProblem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: L10n.text(problem.reason)).font(.system(size: 11)).foregroundColor(theme.editorColors.danger)
            Text(L10n.text("The file was not changed.")).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
            fixButton(problem, identifier: "\(identifier).Fix")
        }
    }

    @ViewBuilder
    private func controls(_ group: EditorTweakGroup) -> some View {
        let bindings = group.controls.compactMap { control in model.binding(for: control, in: group).map { (control, $0) } }
        let summaries = bindings.map { summary(of: $0.0, binding: $0.1) }
        let shared = Self.sharesTargets(bindings.map(\.1)) && Set(summaries.compactMap { $0 }).count == 1
        if shared, let first = bindings.first, let text = summaries[0] {
            affected(text, control: first.0, group: group, identifier: "\(identifier).Select")
        }
        let reservesUnit = group.controls.contains { $0.unit != nil }
        ForEach(bindings, id: \.0.id) { control, binding in
            VStack(alignment: .leading, spacing: 4) {
                if !shared, let text = summary(of: control, binding: binding) {
                    affected(text, control: control, group: group, identifier: "\(identifier).\(control.id).Select")
                }
                EditorTweakControlRow(
                    model: model,
                    group: group,
                    control: control,
                    binding: binding,
                    identifier: "\(identifier).\(control.id)",
                    isNarrow: isNarrow,
                    reservesUnit: reservesUnit
                )
                if case let .broken(problem) = binding.state {
                    brokenActions(control, problem: problem)
                }
            }
        }
    }

    private func brokenActions(_ control: EditorTweakControl, problem: EditorTweakProblem) -> some View {
        let prefix = "\(identifier).\(control.id)"
        return HStack(spacing: 6) {
            if removingControl == control.id {
                button(L10n.tr("Cancel"), "\(prefix).CancelRemove") {
                    removingControl = nil
                }
                button(L10n.tr("Remove control"), "\(prefix).ConfirmRemove") {
                    removingControl = nil
                    model.removeControl(control.id, name: file.name)
                }
            } else {
                fixButton(problem, identifier: "\(prefix).Fix")
                button(L10n.tr("Remove"), "\(prefix).Remove") {
                    removingControl = control.id
                }
            }
        }
    }

    /// "Torch* · 12". Nil for a broken control, which explains itself.
    private func summary(of control: EditorTweakControl, binding: EditorTweakBinding) -> String? {
        if case .broken = binding.state {
            return nil
        }
        // A script's name is the user's own, so only a component's name is translated.
        let owner = control.script ?? L10n.tr(EditorTweakResolver.component(named: binding.typeName)?.displayName ?? binding.typeName)
        let targets: String
        if let pattern = control.targets.name {
            targets = "\(pattern) · \(owner)"
        } else if control.targets.all == true {
            targets = L10n.text("All with \(owner)")
        } else {
            targets = owner
        }
        return L10n.text("\(targets) · objects: \(binding.targets.count)")
    }

    private func affected(_ text: String, control: EditorTweakControl, group: EditorTweakGroup, identifier: String) -> some View {
        Button {
            model.selectNextTarget(of: control, in: group)
        } label: {
            // The arrow is an overlay because a wrapped summary otherwise takes its width.
            Text(verbatim: text)
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 17)
                .overlay(anchor: .trailing) {
                    Text("\u{E5CC}").font(AdaEditorMaterialSymbolFont.font(size: 13))
                }
                .foregroundColor(theme.editorColors.muted)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
        .accessibilityLabel(L10n.text("Select in scene: \(text)"))
        .accessibilityIdentifier(identifier)
    }

    private func fixButton(_ problem: EditorTweakProblem, identifier: String) -> some View {
        button(L10n.tr("Fix with agent"), identifier) {
            onAskAgent(L10n.text("Fix the tweak file \(path). Problem: \(problem.message)"))
        }
    }

    private func button(_ title: String, _ identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title).font(.system(size: 11))
        }
        .buttonStyle(EditorAnimationButtonStyle(colors: theme.editorColors))
        .accessibilityIdentifier(identifier)
    }
}
