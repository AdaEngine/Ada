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
    @Binding var text: String
    let attachmentURLs: [URL]
    let isWorking: Bool
    let removeAttachment: (URL) -> Void
    let pasteImages: @MainActor () -> Bool
    let addAttachment: @MainActor () -> Void
    let submit: () -> Void
    let voice: () -> Void

    var body: some View {
        EditorAgentComposerSurface(cornerRadius: 24, horizontalInset: 12, topInset: 12, bottomInset: 12, usesGlass: true) {
            VStack(spacing: 8) {
                TextEditor(L10n.text("What should change in the game?"), text: _text, showsLineNumbers: false, showsScrollIndicators: true, wrapsLines: true)
                    .onTextEditorPaste(pasteImages)
                    .font(.system(size: 16))
                    .foregroundColor(theme.editorColors.text)
                    .textEditorColors(TextEditorColors(
                        background: .clear,
                        border: .clear,
                        focusedBorder: .clear,
                        gutter: .clear,
                        gutterRule: .clear,
                        currentLineBackground: .clear,
                        selection: theme.editorColors.blue.opacity(0.24)
                    ))
                    .accessibilityIdentifier("AdaEditor.Duo.Prompt")
                    .frame(height: 48)
                if !attachmentURLs.isEmpty {
                    MobileEditorAttachmentPreviews(urls: attachmentURLs, remove: removeAttachment)
                }
                HStack {
                    Button {
                        addAttachment()
                    } label: { symbol("\u{E145}") }
                    .accessibilityLabel(L10n.text("Add attachment"))
                    .accessibilityIdentifier("AdaEditor.Duo.Attach")
                    Spacer()
                    Button(action: voice) { symbol("\u{E029}") }
                    .accessibilityLabel(L10n.text("Voice input"))
                    .accessibilityIdentifier("AdaEditor.Duo.Voice")
                    Button(action: submit) {
                        symbol("\u{E5D8}").foregroundColor(.white)
                            .background(Circle().fill(theme.editorColors.blue))
                    }
                        .accessibilityLabel(L10n.text("Send"))
                        .disabled(isWorking || (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && attachmentURLs.isEmpty))
                        .accessibilityIdentifier("AdaEditor.Duo.Send")
                }
                .buttonStyle(DefaultButtonStyle())
                .foregroundColor(theme.editorColors.text)
            }
        }
        .accessibilityIdentifier("AdaEditor.Duo.Composer")
    }

    private func symbol(_ value: String) -> some View {
        Text(value).font(AdaEditorMaterialSymbolFont.font(size: 22)).frame(width: 44, height: 44)
    }
}
