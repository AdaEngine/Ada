#if os(Windows) || os(Linux)
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation

struct EditorAgentDictationControls: View {
    let model: EditorAgentViewModel
    @Environment(\.theme) private var theme
    @Environment(\.viewProxy) private var viewProxy
    @State private var languageFocused = false
    private var voice: EditorAgentDictation { model.dictation }

    var body: some View {
        let selectedLanguage = voice.language(in: model.projectURL)
        if voice.active {
            HStack(spacing: 5) {
                Button(L10n.text("Cancel")) { voice.cancel() }
                    .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                    .accessibilityIdentifier("AdaEditor.Agent.Dictation.Cancel")
                Button(L10n.text("Done")) { voice.finish() }
                    .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: true))
                    .disabled(voice.phase != .listening)
                    .accessibilityIdentifier("AdaEditor.Agent.Dictation.Finish")
            }
            .font(.system(size: 12, weight: .semibold))
            .keyboardShortcuts([
                KeyboardShortcutAction(.escape) { voice.cancel() },
                KeyboardShortcutAction(.m, modifiers: [.control, .shift], exactModifiers: true, allowsRepeat: false) {
                    voice.finish()
                }
            ])
        } else if EditorStudioExtensionPlatform.current != nil {
            HStack(spacing: 4) {
                HStack(spacing: 2) {
                    Text(verbatim: selectedLanguage.uppercased()).font(.system(size: 11, weight: .semibold))
                    Text("\u{E5CF}").font(AdaEditorMaterialSymbolFont.font(size: 14))
                }
                .foregroundColor(theme.editorColors.text)
                .padding(.horizontal, 4)
                .frame(height: 26)
                .contextMenu(opensOnPrimaryAction: true, keyboardSelection: true, onDismiss: {
                    viewProxy.focusFirstControl()
                }) {
                    ForEach(voice.languages(in: model.projectURL), id: \.self) { code in
                        ContextMenuOption(Self.title(code), isSelected: selectedLanguage == code) {
                            voice.language = code
                        }
                    }
                }
                .onContainedFocusChange { languageFocused = $0 }
                .overlay {
                    if languageFocused {
                        RoundedRectangleShape(cornerRadius: 3)
                            .stroke(theme.editorColors.blue, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                }
                .accessibilityLabel(L10n.tr("Dictation language") + " · " + Self.title(selectedLanguage))
                .editorCommandHelp("Dictation language", shortcut: "Ctrl+Shift+M")
                .accessibilityIdentifier("AdaEditor.Agent.Dictation.Language")
                EditorSceneToolbarButton(
                    title: "Dictate a prompt",
                    symbol: "\u{E029}",
                    identifier: "AdaEditor.Agent.Dictation",
                    isEnabled: model.activeSessionID != nil && model.projectURL != nil && !model.isSubmittingA2UI,
                    compact: true,
                    restingFill: theme.editorColors.background,
                    action: { voice.start(model) }
                )
            }
            .keyboardShortcuts([
                KeyboardShortcutAction(.m, modifiers: [.control, .shift], exactModifiers: true, allowsRepeat: false) {
                    viewProxy.focusFirstControl()
                }
            ])
        }
    }

    static func title(_ code: String) -> String {
        switch code {
        case "ru": "Русский"
        case "uk": "Українська"
        case "en": "English"
        default: Locale.current.localizedString(forLanguageCode: code) ?? code.uppercased()
        }
    }
}

struct EditorAgentDictationStatus: View {
    let model: EditorAgentViewModel
    @Environment(\.theme) private var theme
    private var voice: EditorAgentDictation { model.dictation }

    var body: some View {
        if voice.active || voice.message != nil {
            HStack(spacing: 6) {
                switch voice.phase {
                case .preparing:
                    Text(L10n.text("Preparing dictation…"))
                case .listening:
                    CircleShape().fill(theme.editorColors.danger).frame(width: 7, height: 7)
                    Text(L10n.text("Recording"))
                    Text(verbatim: String(format: "%d:%02d", voice.seconds / 60, voice.seconds % 60))
                    RoundedRectangleShape(cornerRadius: 2)
                        .fill(theme.editorColors.controlInfo)
                        .frame(width: 3 + voice.level * 42, height: 4)
                    Spacer()
                    Text(verbatim: EditorAgentDictationControls.title(voice.language))
                case .finishing:
                    Text(L10n.text("Microphone off. Finishing dictation…"))
                case .idle:
                    if let message = voice.message {
                        Text(L10n.tr(message)).foregroundColor(theme.editorColors.controlWarning)
                        Spacer()
                        if voice.needsPackage {
                            Button(L10n.text("Install…")) {
                                voice.cancel()
                                EditorMenuCommandRouter.shared.perform(.installStudioExtension)
                            }
                            .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                        } else {
                            Button(L10n.text("Retry")) { voice.start(model) }
                                .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                        }
                        Button(L10n.text("Studio Tools")) {
                            voice.cancel()
                            EditorMenuCommandRouter.shared.perform(.showStudioTools)
                        }
                        .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                        EditorSceneToolbarButton(
                            title: "Dismiss",
                            symbol: "\u{E5CD}",
                            identifier: "AdaEditor.Agent.Dictation.Dismiss",
                            compact: true,
                            action: { voice.cancel() }
                        )
                    }
                }
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(theme.editorColors.text)
            .frame(minHeight: 26)
            .accessibilityIdentifier("AdaEditor.Agent.Dictation.Status")
        }
    }
}
#endif
