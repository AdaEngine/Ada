#if os(macOS) || os(Windows) || os(Linux)
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
#if os(macOS)
import AppKit
#endif
import Foundation

struct EditorCLISettingsView: View {
    @Environment(\.theme) private var theme
    @State private var draft = ""
    @State private var fieldFocused = false
    @State private var invalidDraft = false
    @State private var applyTask: Task<Void, Never>?
    @State private var checkTask: Task<Void, Never>?
    @State private var checkResult: EditorCLIVersionCheck?
    @State private var checkedExecutable: URL?

    private let setup = EditorCLISetup.shared

    private var hasChanges: Bool { draft != setup.savedPath }
    private var showsPathError: Bool { invalidDraft || (!hasChanges && setup.availability == .unavailableOverride) }
    private var fieldBorder: Color {
        if showsPathError {
            return theme.editorColors.controlDestructive
        }
        return fieldFocused ? theme.editorColors.controlInfo : theme.editorColors.border
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.text("Tool paths apply to this computer, across all projects. Leave a field empty to use automatic discovery."))
                .font(.system(size: 12))
                .foregroundColor(theme.editorColors.muted)
            Text(L10n.text("CLI executable path"))
                .font(.system(size: 12, weight: .bold))
            HStack(spacing: 8) {
                TextField(L10n.text("Automatic"), text: Binding(get: { draft }, set: updateDraft))
                    .textFieldStyle(PlainTextFieldStyle())
                    .font(.system(size: 12))
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surfaceElevated))
                    .overlay {
                        RoundedRectangleShape(cornerRadius: 6)
                            .stroke(fieldBorder, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                    .onContainedFocusChange { fieldFocused = $0 }
                    .accessibilityLabel(L10n.text("CLI executable path"))
                    .accessibilityIdentifier("AdaEditor.Settings.StudioCLI.Executable")
                #if os(macOS) || os(Windows)
                    Button(L10n.text("Browse…"), action: browse)
                        .buttonStyle(EditorBuildToolButtonStyle(theme: theme, height: 34))
                        .accessibilityIdentifier("AdaEditor.Settings.StudioCLI.Browse")
                #endif
            }
            Text(status.text)
                .font(.system(size: 12))
                .foregroundColor(status.color)
                .frame(minHeight: 18, alignment: .leading)
                .accessibilityIdentifier("AdaEditor.Settings.StudioCLI.Status")
            HStack(spacing: 8) {
                Button(L10n.text("Check CLI"), action: check)
                    .disabled(hasChanges || checkTask != nil || applyTask != nil)
                    .buttonStyle(EditorBuildToolButtonStyle(theme: theme))
                    .accessibilityIdentifier("AdaEditor.Settings.StudioCLI.Check")
                Button(L10n.text("Apply"), action: apply)
                    .disabled(!hasChanges || applyTask != nil)
                    .buttonStyle(EditorBuildToolButtonStyle(theme: theme, prominent: true))
                    .accessibilityIdentifier("AdaEditor.Settings.StudioCLI.Apply")
            }
        }
        .padding(.top, 16)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
        .task { @MainActor in
            draft = setup.savedPath
            await setup.refresh()
        }
        .onDisappear {
            resetCheck()
            resetApply()
        }
    }

    private var status: (text: String, color: Color) {
        if invalidDraft {
            return (L10n.text("Choose a full path to an executable file."), theme.editorColors.controlDestructive)
        }
        if applyTask != nil {
            return (L10n.text("Checking CLI path…"), theme.editorColors.muted)
        }
        if hasChanges {
            return (L10n.text("Apply the path to check the CLI."), theme.editorColors.muted)
        }
        if checkTask != nil {
            return (L10n.text("Checking CLI…"), theme.editorColors.muted)
        }
        if let checkResult, checkedExecutable == setup.availability.executable {
            switch checkResult {
            case .version(let version):
                return (L10n.text("CLI is working · version \(version)"), theme.editorColors.controlPositive)
            case .launchFailed(let code):
                return (L10n.text("Could not run the CLI (exit code \(code)). Check the executable path."), theme.editorColors.controlDestructive)
            case .invalidResponse:
                return (L10n.text("This executable did not return an Ada Studio CLI version."), theme.editorColors.controlDestructive)
            case .timedOut:
                return (L10n.text("The CLI did not respond in time. Try again."), theme.editorColors.controlDestructive)
            }
        }
        switch setup.availability {
        case .found(let url):
            return (L10n.text("CLI found at \(url.path)"), theme.editorColors.muted)
        case .missing:
            return (L10n.text("Ada Studio CLI is not installed"), theme.editorColors.controlWarning)
        case .unavailableOverride:
            return (L10n.text("The saved path is unavailable. Correct it or clear the field for automatic discovery."), theme.editorColors.controlDestructive)
        }
    }

    private func updateDraft(_ path: String) {
        draft = path
        invalidDraft = false
        resetCheck()
        resetApply()
    }

    private func apply() {
        resetCheck()
        invalidDraft = false
        let path = draft
        applyTask = Task { @MainActor in
            let saved = await setup.save(path)
            guard !Task.isCancelled else {
                return
            }
            applyTask = nil
            invalidDraft = !saved
            if saved { draft = setup.savedPath }
        }
    }

    private func check() {
        checkResult = nil
        checkTask = Task { @MainActor in
            await setup.refresh()
            guard !Task.isCancelled else {
                return
            }
            guard let executable = setup.availability.executable else {
                checkTask = nil
                return
            }
            checkedExecutable = executable
            let result = await EditorCLIVersionCheck.run(executable: executable)
            guard !Task.isCancelled else {
                return
            }
            checkTask = nil
            if setup.availability.executable == executable { checkResult = result }
        }
    }

    private func resetApply() {
        applyTask?.cancel()
        applyTask = nil
    }

    private func resetCheck() {
        checkTask?.cancel()
        checkTask = nil
        checkResult = nil
        checkedExecutable = nil
    }

    #if os(macOS)
    private func browse() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = true
        panel.prompt = L10n.tr("Select")
        panel.begin { response in
            if response == .OK, let url = panel.url { updateDraft(url.path) }
        }
    }
    #elseif os(Windows)
    private func browse() {
        Task { @MainActor in
            if case .selected(let urls) = await WindowsProjectFilePicker.files(
                title: L10n.text("Choose Ada Studio CLI"), allowsMultipleSelection: false
            ), let url = urls.first {
                updateDraft(url.path)
            }
        }
    }
    #endif
}
#endif
