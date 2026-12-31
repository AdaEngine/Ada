#if os(iOS) || os(Android)
@_spi(AdaEngine) import AdaEngine
import Foundation
#if os(iOS) && canImport(CTinyASR)
@_spi(Internal) import AdaUI
#endif

struct MobileEditorVoicePanel: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Binding var text: String
    @State private var voice = MobileEditorVoiceSession()
    @State private var awaitingReply = false
    @State private var response: String?
    @State private var submittedText: String?
    let events: [EditorAgentEvent]
    let isAgentRunning: Bool
    let agentStatus: String?
    let agentActivity: EditorAgentActivityState
    var draftID: () -> String = { "" }
    let submit: () -> Bool
    let openKeyboard: () -> Void

    #if os(iOS) && canImport(CTinyASR)
    @Environment(\.viewProxy) private var viewProxy
    @State private var input = MobileEditorVoiceInput.shared
    private var pad: Bool { MobileEditorVoiceInput.isPad }
    private var isCapturing: Bool { voice.dictation.isStarting || voice.dictation.isRecording || voice.dictation.isFinishing }
    private var canStart: Bool { !pad || input.useApple || (input.ready && input.percent == nil && !input.checking) }
    private var preview: String { voice.dictation.partialText }
    #else
    private var pad: Bool { false }
    private var isCapturing: Bool { voice.dictation.isStarting || voice.dictation.isRecording }
    private var canStart: Bool { true }
    private var preview: String { "" }
    #endif

    private var transcript: String {
        if !preview.isEmpty {
            return text.isEmpty ? preview : text + " " + preview
        }
        return text.isEmpty ? submittedText ?? "" : text
    }

    private var activity: MobileVoiceOrbActivity {
        if voice.isSpeaking {
            return .speaking
        }
        if isCapturing {
            return .listening
        }
        return isAgentRunning ? .working : .idle
    }

    private var status: String {
        #if os(iOS) && canImport(CTinyASR)
        if pad {
            if voice.dictation.isFinishing {
                return "Microphone off. Finishing dictation…"
            }
            if input.percent != nil {
                return "The microphone is off."
            }
            if !input.useApple && input.checking {
                return "Checking offline models…"
            }
            if !input.useApple && !input.ready {
                return "Download the offline model"
            }
            if !input.useApple && voice.dictation.isRecording {
                return "Listening · Offline"
            }
        }
        #endif
        if voice.isSpeaking {
            return "Ada is speaking…"
        }
        if voice.dictation.isPreparingModel {
            return "Downloading the speech model…"
        }
        if voice.dictation.isStarting {
            return "Starting microphone…"
        }
        if voice.dictation.isRecording {
            return "Listening…"
        }
        if isAgentRunning {
            return agentStatus ?? "Ada is working…"
        }
        return "Tap the Bubble to speak"
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 16) {
                HStack {
                    Text(L10n.text("Voice with Ada"))
                        .font(MobileEditorFont.font(size: 18))
                    Spacer()
                    symbolButton("\u{E5CD}", identifier: "AdaEditor.Mobile.CloseVoice") {
                        voice.stop()
                        dismiss()
                    }
                }
                #if os(iOS) && canImport(CTinyASR)
                if pad { voiceSettings(narrow: geometry.size.width < 460) }
                #endif
                ZStack {
                    VStack(spacing: 16) {
                        Button(action: toggleListening) {
                            MobileEditorVoiceOrb(activity: activity, audioLevel: voice.dictation.audioLevel)
                                .frame(width: orbDiameter(geometry.size), height: orbDiameter(geometry.size))
                                .allowsHitTesting(false)
                        }
                        .buttonStyle(DefaultButtonStyle())
                        .accessibilityIdentifier("AdaEditor.Mobile.VoiceBubble")
                        .disabled(!canStart && !voice.isSpeaking)
                        Text(verbatim: L10n.tr(status))
                            .font(MobileEditorFont.font(size: 13))
                            .foregroundColor(theme.editorColors.muted)
                            .accessibilityIdentifier("AdaEditor.Mobile.VoiceStatus")
                        if !transcript.isEmpty || response?.isEmpty == false {
                            ScrollView(showsIndicators: true, contentInsets: EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)) {
                                VStack(alignment: .leading, spacing: 20) {
                                    if !transcript.isEmpty {
                                        Text(verbatim: transcript)
                                            .font(MobileEditorFont.font(size: 17))
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .accessibilityIdentifier("AdaEditor.Mobile.VoiceTranscript")
                                    }
                                    if let response {
                                        Text(response)
                                            .font(MobileEditorFont.font(size: 15))
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .accessibilityIdentifier("AdaEditor.Mobile.VoiceReply")
                                    }
                                }
                            }
                            .frame(minHeight: 50, maxHeight: 160)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("AdaEditor.Mobile.VoiceCenter")
                if let error = voice.dictation.errorMessage ?? voice.errorMessage {
                    Text(error)
                        .font(MobileEditorFont.font(size: 12))
                        .foregroundColor(theme.editorColors.muted)
                } else if !isAgentRunning, let agentStatus {
                    Text(agentStatus)
                        .font(MobileEditorFont.font(size: 12))
                        .foregroundColor(theme.editorColors.muted)
                        .lineLimit(3)
                }
                HStack(spacing: 20) {
                    symbolButton("\u{E312}", identifier: "AdaEditor.Mobile.VoiceKeyboard") {
                        voice.stop()
                        openKeyboard()
                    }
                    Spacer()
                    symbolButton(
                        isCapturing || voice.isSpeaking ? "\u{E047}" : "\u{E029}",
                        identifier: "AdaEditor.Mobile.VoiceMicrophone",
                        action: toggleListening
                    )
                    .disabled(!canStart && !voice.isSpeaking)
                    Spacer()
                    Button(action: send) {
                        Text("\u{E163}")
                            .font(AdaEditorMaterialSymbolFont.font(size: 24))
                            .foregroundColor(.white)
                            .frame(width: 52, height: 52)
                            .background(Circle().fill(theme.editorColors.blue))
                    }
                    .disabled((pad && isCapturing) || isAgentRunning || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("AdaEditor.Mobile.SendVoicePrompt")
                }
            }
            .padding(24)
            .frame(maxWidth: 620, maxHeight: .infinity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundColor(theme.editorColors.text)
        .background(theme.editorColors.background.ignoresSafeArea())
        .onAppear {
            awaitingReply = isAgentRunning
            #if DEBUG && targetEnvironment(simulator)
            if CommandLine.arguments.contains("--mobile-voice-layout-qa") {
                return
            }
            #endif
            #if os(iOS) && canImport(CTinyASR)
            if pad {
                input.check()
                return
            }
            #endif
            if !isAgentRunning { listen() }
        }
        .onDisappear {
            voice.stop()
            #if os(iOS) && canImport(CTinyASR)
            if pad { input.cancelDownload() }
            #endif
        }
        .onChange(of: draftID()) { _, _ in
            if pad && isCapturing { voice.stop() }
        }
        .onChange(of: isAgentRunning) { _, running in
            guard awaitingReply, !running else {
                return
            }
            awaitingReply = false
            response = MobileEditorVoiceContent.reply(in: events)
            if let response, agentActivity == .completed { voice.speak(response) }
        }
    }

    private func orbDiameter(_ size: Size) -> Float { min(260, size.width * 0.7, size.height * (pad ? 0.21 : 0.34)) }

    private func symbolButton(_ symbol: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol)
                .font(AdaEditorMaterialSymbolFont.font(size: 26))
                .frame(width: 48, height: 48)
                .background(Circle().fill(theme.editorColors.surface))
        }
        .buttonStyle(DefaultButtonStyle())
        .accessibilityIdentifier(identifier)
    }

    private func toggleListening() {
        if voice.isSpeaking {
            voice.stop()
        } else if isCapturing {
            voice.finishListening()
        } else if !isAgentRunning {
            listen()
        }
    }

    private func listen() {
        guard canStart else {
            return
        }
        #if os(iOS) && canImport(CTinyASR)
        if pad {
            let initial = text
            let owner = draftID()
            let commit: @MainActor (String) -> Void = { final in
                guard draftID() == owner, text == initial, !final.isEmpty else {
                    return
                }
                text = initial.isEmpty ? final : initial + " " + final
            }
            if input.useApple {
                voice.listen(initialText: "") { voice.dictation.previewApple($0) }
                voice.dictation.commitApple = commit
            } else {
                voice.listenOffline(input.models, language: input.language, onFinal: commit)
            }
            return
        }
        #endif
        voice.listen(initialText: text) { text = $0 }
    }

    #if os(iOS) && canImport(CTinyASR)
    private var providerPicker: some View {
        choice(input.useApple ? "Apple Speech" : "TinyASR")
            .contextMenu(opensOnPrimaryAction: true, keyboardSelection: true, onDismiss: {
                viewProxy.focusFirstControl()
            }) {
                ContextMenuOption("TinyASR", isSelected: !input.useApple) { input.useApple = false }
                ContextMenuOption("Apple Speech", isSelected: input.useApple) { input.useApple = true }
                if input.ready {
                    ContextMenuOption(L10n.tr("Remove offline models") + " · 1.0.0") { input.remove() }
                }
            }
            .accessibilityIdentifier("AdaEditor.Mobile.VoiceProvider")
    }

    private func choice(_ title: String) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: title).font(MobileEditorFont.font(size: 15))
            Spacer()
            Text("\u{E5CF}").font(AdaEditorMaterialSymbolFont.font(size: 20))
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(RoundedRectangleShape(cornerRadius: 8).fill(theme.editorColors.surface))
        .accessibilityLabel(title)
    }

    @ViewBuilder
    private var languagePicker: some View {
        if input.useApple {
            Text(L10n.text("System language")).font(MobileEditorFont.font(size: 15))
                .frame(maxWidth: .infinity, minHeight: 44)
        } else {
            choice(input.languageTitle)
                .contextMenu(opensOnPrimaryAction: true, keyboardSelection: true, onDismiss: {
                    viewProxy.focusFirstControl()
                }) {
                    ContextMenuOption("English", isSelected: input.language == "en") { input.language = "en" }
                    ContextMenuOption("Русский", isSelected: input.language == "ru") { input.language = "ru" }
                    ContextMenuOption("Українська", isSelected: input.language == "uk") { input.language = "uk" }
                }
                .accessibilityIdentifier("AdaEditor.Mobile.VoiceLanguage")
        }
    }

    private func actionButton(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: L10n.tr(title))
                .font(MobileEditorFont.font(size: 15))
                .foregroundColor(primary ? .white : theme.editorColors.text)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(RoundedRectangleShape(cornerRadius: 9).fill(primary ? theme.editorColors.blue : theme.editorColors.surface))
        }
        .buttonStyle(DefaultButtonStyle())
    }

    @ViewBuilder
    private func voiceSettings(narrow: Bool) -> some View {
        VStack(spacing: 8) {
            if narrow {
                VStack(spacing: 6) { providerPicker; languagePicker }
            } else {
                HStack(spacing: 10) { providerPicker; languagePicker }
            }
        }
        .disabled(input.capturing || input.percent != nil || input.checking)
        if let percent = input.percent {
            Text(verbatim: L10n.tr("Downloading model…") + " \(percent)%")
                .accessibilityIdentifier("AdaEditor.Mobile.ModelDownloadProgress")
            HStack {
                GeometryReader { proxy in
                    RoundedRectangleShape(cornerRadius: 2)
                        .fill(theme.editorColors.blue)
                        .frame(width: proxy.size.width * Float(percent) / 100, height: 4)
                }
                .frame(height: 4)
                actionButton("Cancel", primary: false) { input.cancelDownload() }
            }
        } else if !input.useApple && !input.ready && !input.checking && !input.capturing {
            Text(L10n.text("English, Russian and Ukrainian · 36 MB"))
                .font(MobileEditorFont.font(size: 13))
            HStack {
                actionButton("Use Apple Speech", primary: false) { input.useApple = true }
                Spacer()
                actionButton(input.failed ? "Retry" : "Download", primary: true) { input.download() }
                    .accessibilityIdentifier("AdaEditor.Mobile.DownloadSpeechModels")
            }
        } else if isCapturing {
            HStack {
                actionButton("Cancel", primary: false) { voice.stop() }
                Spacer()
                actionButton("Done", primary: true) { voice.finishListening() }
                    .disabled(!voice.dictation.isRecording)
            }
        } else if input.useApple {
            Text(L10n.text("Apple Speech may require a connection.")).font(MobileEditorFont.font(size: 13))
        }
        if input.failed && !input.useApple {
            Text(L10n.text("Could not verify the offline models. Try again."))
                .font(MobileEditorFont.font(size: 13))
        }
    }
    #endif

    private func send() {
        guard !(pad && (isCapturing || awaitingReply)), !isAgentRunning, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        voice.stop()
        response = nil
        submittedText = text
        awaitingReply = submit()
    }
}
#endif
