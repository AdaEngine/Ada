@_spi(AdaEngine) import AdaEngine
#if os(Windows)
    @_spi(Internal) import AdaPlatform
    @_spi(Internal) import AdaUI
#endif
import Foundation

/// Own the resize state beside the text editor so the transcript does not rebuild on drag.
struct EditorAgentPromptEditor: View {
    static let minimumDesktopHeight: Float = 58

    private struct InlineHelp: Equatable {
        let title: String
        let bounds: Rect
    }

    private let viewModel: EditorAgentViewModel?
    private let text: Binding<String>
    private let placeholder: String
    private let promptIdentifier: String
    private let resizeIdentifier: String
    private let minimumHeight: Float
    private let allowsResize: Bool
    private let isDocked: Bool
    private let fillsAvailableHeight: Bool
    private let onCaret: ((Rect) -> Void)?
    private let maximumHeight: Float
    private let focusRequest: UInt64
    @State private var composerHeight: Float
    @State private var composerDragStart: Float?
    @State private var inlineHelp: InlineHelp?
    @State private var promptDropID = UUID()
    @Environment(\.theme) private var theme
    @Environment(\.viewProxy) private var viewProxy

    @MainActor
    init(
        viewModel: EditorAgentViewModel,
        isDocked: Bool = false,
        fillsAvailableHeight: Bool = false,
        maximumHeight: Float = 320,
        focusRequest: UInt64 = 0,
        onCaret: ((Rect) -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.text = viewModel.promptBinding
        self.placeholder = onCaret == nil ? "Ask the agent. Use / for commands, @ for context."
            : L10n.text("Message agent - @ to include context, / to include skills and commands")
        self.promptIdentifier = "AdaEditor.Agent.Prompt"
        self.resizeIdentifier = "AdaEditor.Agent.ResizeComposer"
        self.minimumHeight = onCaret == nil ? 64 : Self.minimumDesktopHeight
        self.allowsResize = true
        self.isDocked = isDocked
        self.fillsAvailableHeight = fillsAvailableHeight
        self.onCaret = onCaret
        self.maximumHeight = maximumHeight
        self.focusRequest = focusRequest
        self._composerHeight = State(initialValue: onCaret == nil ? 104 : Self.minimumDesktopHeight)
    }

    @MainActor
    init(text: Binding<String>, placeholder: String, initialHeight: Float = 128, promptIdentifier: String) {
        self.viewModel = nil
        self.text = text
        self.placeholder = placeholder
        self.promptIdentifier = promptIdentifier
        self.resizeIdentifier = "AdaEditor.Mobile.ResizeComposer"
        self.minimumHeight = 120
        self.allowsResize = false
        self.isDocked = false
        self.fillsAvailableHeight = false
        self.onCaret = nil
        self.maximumHeight = 320
        self.focusRequest = 0
        self._composerHeight = State(initialValue: min(320, max(120, initialHeight)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if allowsResize && !fillsAvailableHeight {
                ZStack {
                    if onCaret == nil {
                        RoundedRectangleShape(cornerRadius: 2)
                            .fill(theme.editorColors.muted.opacity(0.6))
                            .frame(width: 28, height: 3)
                    }
                    EditorResizeHandle(axis: .vertical) { translation in
                        let start = composerDragStart ?? editorHeight
                        composerDragStart = start
                        composerHeight = min(maximumHeight, max(minimumHeight, start - translation.height))
                    } onResizeEnded: {
                        composerDragStart = nil
                    }
                }
                .frame(height: 10)
                .accessibilityIdentifier(resizeIdentifier)
            }

            if onCaret == nil {
                prompt(in: nil)
            } else {
                GeometryReader { geometry in
                    prompt(in: geometry)
                        .overlay {
                            if viewModel?.sceneEntityDrop.targetedPromptID == promptDropID {
                                RectangleShape()
                                    .stroke(theme.editorColors.blue, lineWidth: 1)
                                    .allowsHitTesting(false)
                                    .accessibilityIdentifier("AdaEditor.Agent.SceneDropTarget")
                            }
                        }
                        .overlay {
                            if viewModel?.fileDrop.targetedPromptID == promptDropID {
                                RectangleShape()
                                    .stroke(theme.editorColors.blue, lineWidth: 1)
                                    .allowsHitTesting(false)
                                    .accessibilityIdentifier("AdaEditor.Agent.FileDropTarget")
                            }
                        }
                        #if os(macOS)
                            .overlay { macFileDropTarget }
                        #elseif os(Windows)
                            .onChange(of: geometry.frame(in: .global)) { _, _ in updateWindowsFileDrop(in: geometry) }
                            .onChange(of: viewModel?.fileDrop.revision) { _, _ in updateWindowsFileDrop(in: geometry) }
                        #endif
                        .onAppear {
                            registerSceneDrop(in: geometry)
                            viewModel?.fileDrop.mount(promptDropID)
                            #if os(Windows)
                                updateWindowsFileDrop(in: geometry)
                            #endif
                        }
                        .onDisappear {
                            viewModel?.sceneEntityDrop.unregisterPrompt(id: promptDropID)
                            viewModel?.fileDrop.unmount(promptDropID)
                        }
                }
                .frame(height: fillsAvailableHeight ? nil : editorHeight)
            }
        }
        .onChange(of: viewModel?.activeSessionID) { previous, current in
            inlineHelp = nil
            guard onCaret != nil, previous != nil, current != nil else {
                return
            }
            restoreFocus()
        }
        .onChange(of: focusRequest) { _, _ in restoreFocus() }
    }

    private func restoreFocus() {
        Task { @MainActor in
            await Task.yield()
            viewProxy.focusFirstControl()
        }
    }

    private func registerSceneDrop(in geometry: GeometryProxy) {
        guard let viewModel else {
            return
        }
        let proxy = viewProxy
        viewModel.sceneEntityDrop.registerPrompt(id: promptDropID, frame: { geometry.frame(in: .global) }) { [weak viewModel] context in
            guard let viewModel else {
                return
            }
            viewModel.insertInline(.scene(context))
            Task { @MainActor in
                await Task.yield()
                proxy.focusFirstControl()
            }
        }
    }

    #if os(macOS)
        @ViewBuilder
        private var macFileDropTarget: some View {
            if let viewModel, viewModel.projectURL != nil {
                let id = promptDropID
                EditorNativeFileDropTarget(
                    isEnabled: true,
                    onDrop: { [weak viewModel] sequence, files in
                        guard let viewModel, viewModel.fileDrop.acceptsMacDrop(sequence, prompt: id) else {
                            return false
                        }
                        return Self.attachDroppedFiles(files, to: viewModel, prompt: id, revision: viewModel.fileDrop.revision)
                    },
                    onHover: { [weak viewModel] sequence, files, canCopy in
                        viewModel?.fileDrop.updateMacDrag(sequence, urls: files, prompt: id, canCopy: canCopy) ?? false
                    },
                    onExit: { [weak viewModel] in
                        guard let drop = viewModel?.fileDrop else {
                            return
                        }
                        drop.setTargeted(false, prompt: id, revision: drop.revision)
                    }
                )
                .nativeRenderingMode(.overlay)
                .allowsHitTesting(false)
            }
        }
    #elseif os(Windows)
        private func updateWindowsFileDrop(in geometry: GeometryProxy) {
            guard let viewModel, viewModel.projectURL != nil, let window = geometry.window else {
                return
            }
            let drop = viewModel.fileDrop
            let id = promptDropID
            let revision = drop.revision
            guard drop.isCurrent(id, revision: revision),
                  let destination = drop.windowsDestination ?? WindowsNativeFileDrop.attach(to: window)
            else { return }
            drop.windowsDestination = destination
            destination.setTarget(
                id: id,
                revision: revision,
                frame: geometry.frame(in: .global),
                accepts: EditorAgentFileDrop.hasReadableFiles,
                onHover: { [weak drop] targeted in
                    drop?.setTargeted(targeted, prompt: id, revision: revision)
                },
                onDrop: { [weak viewModel] files in
                    guard let viewModel else {
                        return
                    }
                    _ = Self.attachDroppedFiles(files, to: viewModel, prompt: id, revision: revision)
                }
            )
        }
    #endif

    private static func attachDroppedFiles(
        _ urls: [URL], to model: EditorAgentViewModel, prompt: UUID, revision: UInt64
    ) -> Bool {
        guard model.fileDrop.isCurrent(prompt, revision: revision),
              model.attachDroppedFiles(urls)
        else { return false }
        model.dismissCompletions()
        model.fileDrop.requestFocus()
        return true
    }

    private var editorHeight: Float { min(maximumHeight, max(composerHeight, isDocked ? 70 : minimumHeight)) }

    @ViewBuilder
    private func prompt(in geometry: GeometryProxy?) -> some View {
        #if os(Windows) || os(Linux)
        editablePrompt(in: geometry)
            .textEditorEditable(viewModel?.isDictating != true)
            .allowsHitTesting(viewModel?.isDictating != true)
            .overlay {
                if let viewModel, viewModel.isDictating {
                    ScrollView(.vertical) {
                        Text(verbatim: viewModel.inlineDraft.plainText(viewModel.dictation.preview))
                            .font(.system(size: 14))
                            .foregroundColor(theme.editorColors.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.editorColors.surface)
                    .accessibilityIdentifier("AdaEditor.Agent.Dictation.Preview")
                }
            }
        #else
        editablePrompt(in: geometry)
        #endif
    }

    private func editablePrompt(in geometry: GeometryProxy?) -> some View {
        let fileDropFocus = viewModel?.fileDrop.focusRequest
        return TextEditor(
            onCaret == nil ? placeholder : "",
            text: text,
            sourceInteraction: sourceInteraction(in: geometry),
            showsLineNumbers: false,
            showsScrollIndicators: viewModel != nil,
            wrapsLines: true
        )
        .textEditorAutofocus(fileDropFocus != nil, requestID: fileDropFocus ?? 0)
        .font(.system(size: 14))
        .foregroundColor(theme.editorColors.text)
        .accentColor(.white)
        .frame(height: fillsAvailableHeight ? geometry?.size.height : editorHeight)
        .frame(minWidth: 0, maxWidth: .infinity)
        .textEditorColors(composerTextEditorColors)
        .onTextEditorPaste {
            guard onCaret != nil, let viewModel, !viewModel.isDictating else {
                return false
            }
            return EditorAgentClipboardAttachment.paste(into: viewModel)
        }
        .accessibilityIdentifier(promptIdentifier)
        .overlay(anchor: .topLeading) {
            if onCaret != nil, text.wrappedValue.isEmpty {
                Text(verbatim: placeholder)
                    .font(.system(size: 13))
                    .foregroundColor(theme.editorColors.muted)
                    .lineLimit(3)
                    .accessibilityIdentifier("AdaEditor.Agent.PromptHint")
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                    .allowsHitTesting(false)
            }
        }
        .overlay(anchor: .topLeading) {
            if let inlineHelp, let geometry {
                let width = min(320, max(32, geometry.size.width - 8))
                Text(verbatim: inlineHelp.title)
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(6)
                    .frame(maxWidth: width, alignment: .leading)
                    .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surface))
                    .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 4) }
                    .offset(
                        x: min(max(4, inlineHelp.bounds.minX), max(4, geometry.size.width - width - 4)),
                        y: min(max(4, inlineHelp.bounds.maxY + 4), max(4, geometry.size.height - 32))
                    )
                    .accessibilityIdentifier("AdaEditor.Agent.AttachmentHelp")
                    .allowsHitTesting(false)
            }
        }
    }

    private func sourceInteraction(in geometry: GeometryProxy?) -> TextEditorSourceInteraction? {
        guard let viewModel else {
            return nil
        }
        var interaction = TextEditorSourceInteraction(
            focusedRange: viewModel.promptCompletionFocus,
            onCaretViewportRectChange: { position, caret in
                if let geometry, let onCaret {
                    let origin = geometry.frame(in: .global).origin
                    onCaret(Rect(x: origin.x + caret.minX, y: origin.y + caret.minY, width: caret.width, height: caret.height))
                }
                // Pointer moves report viewport changes without requesting completion.
                // Ignore repeated layout reports at the same source position.
                let text = viewModel.prompt
                let prefix = text.prefix(viewModel.promptCaretOffset ?? text.count)
                let lines = prefix.split(separator: "\n", omittingEmptySubsequences: false)
                let previous = TextEditorSourcePosition(line: lines.count - 1, column: lines.last?.count ?? 0)
                guard position != previous else {
                    return
                }
                viewModel.updatePromptCaret(position, text: text)
            },
            onCaretChange: viewModel.updatePromptCaret,
            onRequestCompletion: { _, _ in
                viewModel.dismissCompletions()
                viewModel.dismissPromptSuggestions()
            },
            onMoveCompletionSelection: viewModel.moveCompletionSelection,
            onAcceptCompletion: { viewModel.submitPromptFromKeyboard(attachingFile: onCaret != nil) },
            onSelectionChange: { range, _ in viewModel.updatePromptSelection(range, in: viewModel.prompt) }
        )
        interaction.inlineEditRevision = viewModel.inlineEditRevision
        interaction.inlineHistoryScope = viewModel.activeSessionID
        interaction.inlineUndoOnMount = viewModel.inlineUndoOnMount
        if onCaret != nil {
            interaction.onInlineItemHelp = { title, bounds in
                let next = title.map { InlineHelp(title: $0, bounds: bounds) }
                if inlineHelp != next { inlineHelp = next }
            }
            interaction.inlineItems = viewModel.inlineDraft.items.mapValues { item in
                TextEditorInlineItem(
                    title: item.title,
                    icon: item.symbol,
                    iconFont: AdaEditorMaterialSymbolFont.font(size: 13),
                    background: theme.editorColors.surface,
                    border: theme.editorColors.border,
                    accent: theme.editorColors.blue
                )
            }
        }
        return interaction
    }

    private var composerTextEditorColors: TextEditorColors {
        TextEditorColors(
            background: onCaret == nil ? theme.editorColors.surface : .clear,
            border: Color.clear,
            focusedBorder: Color.clear,
            gutter: Color.clear,
            gutterRule: Color.clear,
            currentLineBackground: Color.clear,
            selection: theme.editorColors.blue.opacity(0.24)
        )
    }
}
