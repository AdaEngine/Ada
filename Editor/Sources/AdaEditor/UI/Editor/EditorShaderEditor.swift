#if os(macOS) || os(Windows) || os(Linux)
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation

struct EditorShaderEditor: View {
    let viewModel: EditorViewModel
    let width: Float
    @State private var nameFocused = false
    @State private var hint: String?
    @State private var caret: (id: String, position: EditorSourceLocation)?
    @Environment(\.theme) private var theme
    private var session: EditorShaderSession { viewModel.shaderSession }
    private var targetNames: [String] { ["Sprite", "2D Camera"] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if session.publishing {
                        Text(L10n.tr("Importing…")).font(.system(size: 12))
                    } else if session.needsDecision && session.invalidFields.isEmpty {
                        Text(L10n.tr("Save shader changes?")).font(.system(size: 12))
                        action("Save") { session.save() }
                        action("Discard") { session.discard() }
                        action("Cancel") { session.cancelDecision() }
                    } else if !session.invalidFields.isEmpty {
                        Text(L10n.tr("Reset incompatible fields and save affected scenes?") + " " + session.invalidFields.joined(separator: ", ")).font(.system(size: 12))
                        action("Reset and save scenes") { session.confirmReset() }
                        action("Cancel") { session.cancelDecision() }
                    } else if let document = session.document {
                        toolbar(document)
                    } else {
                        newShader
                    }
                }
                .foregroundColor(theme.editorColors.text)
                .padding(.horizontal, 10)
            }
            .frame(height: 36)
            .background(theme.editorColors.surface)

            if let document = session.document {
                GeometryReader { region in
                    code(document)
                        .id(document.id)
                        .disabled(session.publishing)
                        .frame(width: region.size.width, height: region.size.height, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                Text(L10n.tr("Open a shader in Assets or create a shader here."))
                    .font(.system(size: 12))
                    .foregroundColor(theme.editorColors.muted)
                    .padding(12)
                Spacer()
            }
            statusBar
        }
        .overlay {
            if let hint {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Text(verbatim: hint)
                            .font(.system(size: 12))
                            .foregroundColor(theme.editorColors.text)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .frame(height: 26)
                            .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surfaceElevated))
                            .overlay { RoundedRectangleShape(cornerRadius: 4).stroke(theme.editorColors.border, lineWidth: 1) }
                            .padding(.trailing, 10)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 38)
                .allowsHitTesting(false)
            }
        }
        .accessibilityIdentifier("AdaEditor.Shader.Editor")
    }

    @ViewBuilder private var newShader: some View {
        Text(L10n.tr("Name")).font(.system(size: 12))
        TextField(L10n.tr("Shader name"), text: Binding(get: { session.newName }, set: { session.newName = $0 }))
            .font(.system(size: 12))
            .foregroundColor(theme.editorColors.text)
            .textFieldStyle(PlainTextFieldStyle())
            .padding(.horizontal, 8)
            .frame(width: 158, height: 28)
            .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surfaceElevated))
            .overlay {
                RoundedRectangleShape(cornerRadius: 4)
                    .stroke(nameFocused ? theme.editorColors.blue : theme.editorColors.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .onContainedFocusChange { nameFocused = $0 }
            .accessibilityLabel(L10n.tr("Shader name"))
            .accessibilityIdentifier("AdaEditor.Shader.Name")
        EditorEnumField(
            cases: ["WESL", "Godot"],
            selection: Binding(get: { session.newLanguage }, set: { session.newLanguage = $0 }),
            accessibilityID: "AdaEditor.Shader.Language"
        ).frame(width: 104)
        targetPicker(new: true)
        action("New Shader") {
            guard let root = viewModel.projectAssetsURL else {
                return session.report("Open a project first.")
            }
            session.create(in: root)
        }
    }

    private func toolbar(_ document: EditorTextDocument) -> some View {
        let limit = max(4, Int((width - 348) / 10))
        let name = document.title.count > limit ? String(document.title.prefix(limit - 1)) + "…" : document.title
        let save = session.dirty ? "Save" : (session.imported ? "Reimport" : "Import")
        let title = document.title + (session.dirty ? " · " + L10n.tr("Unsaved changes") : "")
        let preview = L10n.tr("Live shader preview") + " · " + L10n.tr(session.live ? "On" : "Off")
        return HStack(spacing: 4) {
            symbol("\u{E3A5}", color: theme.editorColors.purple)
            Text(verbatim: name).font(.system(size: 12))
                .lineLimit(1)
                .onHover { showHint(title, hovered: $0) }
                .accessibilityLabel(title)
            if session.dirty {
                Circle().fill(theme.editorColors.blue).frame(width: 6, height: 6)
            }
            icon("Close", "\u{E5CD}") { session.close() }
            Spacer(minLength: 0)
            targetPicker(new: false)
            RectangleShape().fill(theme.editorColors.border).frame(width: 1, height: 18).padding(.horizontal, 5)
            Toggle(preview, isOn: Binding(get: { session.live }, set: { hint = nil; session.setLive($0) }))
                .toggleStyle(ShaderPreviewStyle())
                .onHover { showHint(preview, hovered: $0) }
                .accessibilityLabel(preview)
                .accessibilityIdentifier("AdaEditor.Shader.Live")
            icon("Compile", "\u{EA0B}") { session.compile() }
            icon(save, save == "Save" ? "\u{E161}" : save == "Reimport" ? "\u{E5D5}" : "\u{E2C4}") { session.save() }
        }
        .frame(width: max(370, width - 20), height: 36)
        .onHover { if !$0 { hint = nil } }
    }

    private func showHint(_ title: String, hovered: Bool) {
        if hovered { hint = title } else if hint == title { hint = nil }
    }

    private func symbol(_ glyph: String, color: Color) -> some View {
        Text(verbatim: glyph)
            .environment(\.font, AdaEditorMaterialSymbolFont.font(size: 18))
            .foregroundColor(color)
    }

    private func icon(_ label: String, _ glyph: String, action: @escaping () -> Void) -> some View {
        #if os(macOS)
            let shortcut = "Cmd+S"
        #else
            let shortcut = "Ctrl+S"
        #endif
        let title = L10n.tr(label == "Import" ? "Import shader" : label) + (label == "Save" && session.editing ? " · " + shortcut : "")
        return Button(action: {
            hint = nil
            action()
        }) {
            symbol(glyph, color: theme.editorColors.text).frame(width: 28, height: 28)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 4))
        .onHover { showHint(title, hovered: $0) }
        .accessibilityLabel(title)
        .accessibilityIdentifier("AdaEditor.Shader." + label)
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal) {
                Button(action: { session.revealError() }) {
                    HStack(spacing: 6) {
                        if !session.status.isEmpty {
                            symbol(session.failed ? "\u{E000}" : "\u{E88E}", color: session.failed ? theme.editorColors.danger : theme.editorColors.muted)
                        }
                        Text(verbatim: session.status).font(.system(size: 12))
                            .foregroundColor(session.failed ? theme.editorColors.danger : theme.editorColors.text)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                }
                .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 4))
                .accessibilityIdentifier("AdaEditor.Shader.Status")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let document = session.document {
                if width >= 640 {
                    let position = caret?.id == document.id ? caret?.position : nil
                    let point = position ?? EditorSourceLocation(line: 0, character: 0)
                    Text(verbatim: "\(L10n.tr("Ln")) \(point.line + 1), \(L10n.tr("Col")) \(point.character + 1)").font(.system(size: 12))
                    RectangleShape().fill(theme.editorColors.border).frame(width: 1, height: 14)
                }
                Text(verbatim: document.language == .glsl ? "Godot" : "WESL").font(.system(size: 12))
                    .padding(.trailing, 10)
            }
        }
        .foregroundColor(theme.editorColors.text)
        .frame(height: 28)
        .background(theme.editorColors.surface)
    }

    private func targetPicker(new: Bool) -> some View {
        EditorEnumField(
            cases: targetNames,
            selection: Binding(
                get: { targetNames[(new ? session.newCamera : session.camera) ? 1 : 0] },
                set: { name in
                    if new { session.newCamera = name == targetNames[1] } else { session.setTarget(name == targetNames[1]) }
                }
            ),
            accessibilityID: "AdaEditor.Shader.Target",
            leadingSymbol: new ? nil : "\u{E53B}"
        )
        .frame(width: 126)
        .disabled(!new && session.targetLocked)
    }

    private func action(_ label: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(L10n.tr(label == "Import" ? "Import shader" : label))
                .foregroundColor(theme.editorColors.text)
                .font(.system(size: 12))
                .padding(.horizontal, 9)
                .frame(height: 28)
        }
        .buttonStyle(EditorFieldButtonStyle(theme: theme))
        .accessibilityIdentifier("AdaEditor.Shader." + label)
    }

    private func code(_ document: EditorTextDocument) -> some View {
        let workbench = viewModel.workbench
        return EditorCodeFileView(
            document: document,
            text: Binding(
                get: { session.document?.content ?? "" },
                set: { if document.id == session.document?.id { session.edit($0) } }
            ),
            fontSize: workbench.codeFontSize,
            fontFamily: workbench.codeFontFamily,
            fontWeight: workbench.codeFontWeight,
            keywordFontWeight: workbench.keywordFontWeight,
            colorPalette: workbench.codeColorPalette,
            onSourceHover: nil,
            onGoToDefinition: nil,
            onCompletionPosition: nil,
            onCompletionRequest: nil,
            onApplyCompletion: nil,
            onMoveCompletionSelection: nil,
            onAcceptCompletion: nil,
            onTextSelection: { _, range, _ in
                if session.document?.selectionRange != range { session.document?.selectionRange = range }
            },
            onChatSelection: nil,
            sourceContextMenuItems: nil,
            showsFileHeader: false,
            onEditorFocus: { if document.id == session.document?.id { session.editing = $0 } },
            onCaretMove: { position in
                if document.id == session.document?.id, caret?.id != document.id || caret?.position != position {
                    caret = (document.id, position)
                }
            }
        )
        .accessibilityIdentifier("AdaEditor.Shader.Code")
    }
}

private struct ShaderPreviewStyle: ToggleStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        let active = configuration.isOn.wrappedValue
        return Button(action: { configuration.isOn.wrappedValue.toggle() }) {
            Text(verbatim: active ? "\u{E8F4}" : "\u{E8F5}")
                .environment(\.font, AdaEditorMaterialSymbolFont.font(size: 18))
                .foregroundColor(active ? theme.editorColors.blue : theme.editorColors.text)
                .frame(width: 28, height: 28)
                .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.blue.opacity(active ? 0.18 : 0)))
                .overlay {
                    if active {
                        RoundedRectangleShape(cornerRadius: 4).stroke(theme.editorColors.blue.opacity(0.55), lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                }
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 4))
    }
}
#endif
