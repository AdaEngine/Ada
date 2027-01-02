@_spi(AdaEngine) import AdaEngine
import Foundation

struct MobileEditorDuoGamePane: View {
    let runtime: EditorAdaScriptProjectRuntimeSession
    let visible: Bool
    let fullscreen: () -> Void
    let returnToScene: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            MobileEditorDuoPlaybackControls(runtime: runtime, fullscreen: fullscreen, returnToScene: returnToScene)
            runtime.view
                .id(ObjectIdentifier(runtime.view.performanceSession))
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .mask(RoundedRectangleShape(cornerRadius: 16))
                .accessibilityIdentifier("AdaEditor.Duo.GameViewport")
        }
        .padding(12)
        .accessibilityIdentifier("AdaEditor.Duo.GamePane")
        .onAppear { runtime.setPreviewVisible(visible) }
        .onChange(of: visible) { _, shown in runtime.setPreviewVisible(shown) }
        .onChange(of: runtime.playback?.isReady) { _, _ in runtime.setPreviewVisible(visible) }
    }
}

private struct MobileEditorDuoPlaybackControls: View {
    @Environment(\.theme) private var theme
    @State private var restartError: String?
    let runtime: EditorAdaScriptProjectRuntimeSession?
    let fullscreen: () -> Void
    let returnToScene: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button(action: returnToScene) {
                    Text(L10n.text("Scene"))
                        .font(.system(size: 14))
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .glassEffect(.regular, in: .capsule)
                }
                .accessibilityIdentifier("AdaEditor.Duo.Scene")
                Spacer(minLength: 0)
                if let playback = runtime?.playback {
                    Button(action: playback.togglePause) {
                        Text(playback.isPaused ? "\u{E037}" : "\u{E034}")
                            .font(AdaEditorMaterialSymbolFont.font(size: 22))
                            .frame(width: 44, height: 44)
                    }
                    .disabled(!playback.isReady)
                    .accessibilityLabel(playback.isPaused ? L10n.text("Resume") : L10n.text("Pause"))
                }
                MobileEditorLocalDestination(compact: true)
                Button {
                    do {
                        try runtime?.restart()
                        restartError = nil
                    } catch {
                        restartError = error.localizedDescription
                    }
                } label: {
                    Text("\u{E5D5}").font(AdaEditorMaterialSymbolFont.font(size: 22))
                        .frame(width: 44, height: 44)
                }
                .disabled(runtime == nil)
                .accessibilityLabel(L10n.text("Restart"))
                .accessibilityIdentifier("AdaEditor.Duo.Restart")
                Button(action: fullscreen) {
                    Text("\u{E5D0}").font(AdaEditorMaterialSymbolFont.font(size: 22))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(L10n.text("Full screen"))
                .accessibilityIdentifier("AdaEditor.Duo.Fullscreen")
            }
            if let restartError {
                Text(restartError).font(MobileEditorFont.font(size: 12)).foregroundColor(theme.editorColors.muted)
            }
        }
        .foregroundColor(theme.editorColors.text)
        .buttonStyle(DefaultButtonStyle())
    }
}

struct MobileEditorInlineComposer: View {
    @Environment(\.theme) private var theme
    @Environment(\.editorAgentTextScale) private var textScale
    @Binding var text: String
    let attachmentURLs: [URL]
    let isWorking: Bool
    var usesGlass = true
    let removeAttachment: (URL) -> Void
    let pasteImages: @MainActor () -> Bool
    let addAttachment: @MainActor () -> Void
    let submit: () -> Void
    let voice: () -> Void

    private var target: Float { EditorAgentControlSize.height(compact: true) }
    private var canSend: Bool {
        !isWorking && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachmentURLs.isEmpty)
    }

    var body: some View {
        VStack(spacing: 4) {
            if !attachmentURLs.isEmpty {
                MobileEditorAttachmentPreviews(urls: attachmentURLs, remove: removeAttachment)
            }
            EditorAgentComposerSurface(cornerRadius: 28, horizontalInset: 4, topInset: 4, bottomInset: 4, usesGlass: usesGlass) {
                HStack(spacing: 8) {
                    Button {
                        addAttachment()
                    } label: { EditorUIDesignerSymbol(code: "\u{E145}", size: 19) }
                    .buttonStyle(MobileEditorGlassControlStyle())
                    .accessibilityLabel(L10n.tr("Add attachment"))
                    .accessibilityIdentifier("AdaEditor.Duo.Attach")

                    TextEditor(L10n.tr("Message Ada…"), text: _text, showsLineNumbers: false, showsScrollIndicators: false, wrapsLines: true)
                        .onTextEditorPaste(pasteImages)
                        .textEditorColors(TextEditorColors(
                            background: .clear, border: .clear, focusedBorder: .clear, gutter: .clear,
                            gutterRule: .clear, currentLineBackground: .clear, selection: theme.editorColors.blue.opacity(0.24)
                        ))
                        .font(.system(size: 14 * textScale))
                        .foregroundColor(theme.editorColors.text)
                        .frame(height: target)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel(L10n.tr("Message Ada…"))
                        .accessibilityIdentifier("AdaEditor.Duo.Prompt")

                    if text.isEmpty && attachmentURLs.isEmpty {
                        Button(action: voice) { EditorUIDesignerSymbol(code: "\u{E029}", size: 19) }
                            .buttonStyle(MobileEditorGlassControlStyle())
                            .accessibilityLabel(L10n.text("Voice input"))
                            .accessibilityIdentifier("AdaEditor.Duo.Voice")
                    }
                    Button(action: send) {
                        EditorUIDesignerSymbol(code: "\u{E163}", size: 19)
                            .foregroundColor(canSend ? theme.editorColors.controlInfo : theme.editorColors.muted)
                    }
                    .buttonStyle(MobileEditorGlassControlStyle())
                    .disabled(!canSend)
                    .accessibilityLabel(L10n.tr("Send message"))
                    .accessibilityIdentifier("AdaEditor.Duo.Send")
                }
                .foregroundColor(theme.editorColors.text)
            }
        }
        .accessibilityIdentifier("AdaEditor.Duo.Composer")
    }

    private func send() {
        if canSend { submit() }
    }
}

/// Feedback inside a shared glass material, without adding a separate refractive surface.
struct MobileEditorGlassControlStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        let focused = configuration.state.contains(.focused)
        let active = configuration.isHighlighted || focused
        let fill = configuration.isPressed ? theme.editorColors.text.opacity(0.20)
            : active ? theme.editorColors.text.opacity(0.11) : .clear
        let height = EditorAgentControlSize.height(compact: true)
        return configuration.label
            .frame(minWidth: height, minHeight: height)
            .background(Capsule().fill(fill))
            .overlay {
                Capsule().stroke(focused ? theme.editorColors.controlInfo : .clear, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .opacity(configuration.state.isEnabled ? 1 : 0.53)
    }
}
