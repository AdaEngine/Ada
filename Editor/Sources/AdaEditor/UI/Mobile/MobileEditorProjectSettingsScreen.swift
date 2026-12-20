#if os(iOS) || os(Android)
@_spi(AdaEngine) import AdaEngine
import AdaScriptCompilerCore
import Foundation

struct MobileEditorProjectSettingsScreen: View {
    @Environment(\.theme) private var theme
    @State private var title: String
    @State private var errorMessage = ""
    @State private var confirmsDeletion = false
    @State private var policy: AdaScriptContractMode?
    private let projectID: UUID
    let isBusy: Bool
    let rename: (String) throws -> Void
    let delete: () throws -> Void
    let showSessions: () -> Void
    let showPublication: () -> Void

    init(
        project: MobileEditorProject,
        isBusy: Bool,
        rename: @escaping (String) throws -> Void,
        delete: @escaping () throws -> Void,
        showSessions: @escaping () -> Void,
        showPublication: @escaping () -> Void
    ) {
        projectID = project.id
        _title = State(initialValue: project.title)
        self.isBusy = isBusy
        self.rename = rename
        self.delete = delete
        self.showSessions = showSessions
        self.showPublication = showPublication
    }

    var body: some View {
        MobileEditorPageScrollView {
            VStack(alignment: .leading, spacing: 20) {
                MobileEditorCard {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(L10n.text("Project name"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(theme.editorColors.muted)
                        TextField(L10n.text("Project name"), text: $title)
                            .textFieldStyle(PlainTextFieldStyle())
                            .font(.system(size: 17))
                            .padding(.horizontal, 12)
                            .frame(height: 48)
                            .background(RoundedRectangleShape(cornerRadius: 12).fill(theme.editorColors.background))
                            .overlay { RoundedRectangleShape(cornerRadius: 12).stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false) }
                            .accessibilityIdentifier("AdaEditor.Mobile.ProjectName")
                        settingsButton("Save name", color: theme.editorColors.blue) {
                            do {
                                try rename(title)
                                errorMessage = "Project renamed."
                            } catch { errorMessage = error.localizedDescription }
                        }
                        .disabled(isBusy || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .foregroundColor(theme.editorColors.text)
                    .padding(16)
                }
                MobileEditorCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L10n.text("AdaScript contracts")).font(.system(size: 14, weight: .semibold))
                        ForEach(AdaScriptContractMode.allCases, id: \.self) { mode in
                            let selected = policy == mode
                            Button(action: { changeContracts(mode) }) {
                                HStack {
                                    Text(L10n.tr(mode.settingsName)).font(.system(size: 15))
                                    Spacer()
                                    if selected {
                                        Text("\u{E5CA}").font(AdaEditorMaterialSymbolFont.font(size: 18))
                                    }
                                }
                                .foregroundColor(theme.editorColors.text)
                                .padding(.horizontal, 12)
                                .frame(height: 46)
                                .background(RoundedRectangleShape(cornerRadius: 8).fill(
                                    selected ? theme.editorColors.blue.opacity(0.22) : theme.editorColors.background
                                ))
                            }
                            .buttonStyle(DefaultButtonStyle())
                            .disabled(isBusy || policy == nil)
                            .accessibilityIdentifier("AdaEditor.Mobile.Contracts." + mode.rawValue)
                        }
                        if let policy {
                            Text(L10n.tr(policy.settingsHelp)).font(.system(size: 13))
                        }
                    }
                    .foregroundColor(theme.editorColors.text)
                    .padding(16)
                }
                .onAppear { changeContracts(nil) }
                settingsButton("Publish", color: theme.editorColors.blue, showsChevron: true, action: showPublication)
                    .disabled(isBusy)
                    .accessibilityIdentifier("AdaEditor.Mobile.Publish")
                settingsButton("Previous sessions", color: theme.editorColors.surface, showsChevron: true, action: showSessions)
                    .accessibilityIdentifier("AdaEditor.Mobile.ProjectSessions")
                MobileEditorCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L10n.text("Delete project")).font(.system(size: 17, weight: .semibold))
                        Text(L10n.text("Removes this project, its files and saved sessions from this device."))
                            .font(.system(size: 14))
                            .foregroundColor(theme.editorColors.muted)
                        settingsButton("Delete project", color: Color(red: 0.92, green: 0.20, blue: 0.23)) { confirmsDeletion = true }
                            .disabled(isBusy)
                            .accessibilityIdentifier("AdaEditor.Mobile.DeleteProject")
                    }
                    .foregroundColor(theme.editorColors.text)
                    .padding(16)
                }
                if isBusy {
                    Text(L10n.text("Wait for the agent to finish before changing this project."))
                        .foregroundColor(theme.editorColors.muted)
                }
                if !errorMessage.isEmpty {
                    Text(errorMessage).font(MobileEditorFont.font(size: 13)).foregroundColor(theme.editorColors.muted)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
        .background(theme.editorColors.background)
        .alert("Delete this project?", isPresented: $confirmsDeletion) {
            Button(L10n.text("Cancel"), role: .cancel) {}
            Button(L10n.text("Delete"), role: .destructive) {
                do { try delete() } catch { errorMessage = error.localizedDescription }
            }
        } message: {
            Text(L10n.text("The project files and saved sessions will be deleted from this device."))
        }
    }

    private func changeContracts(_ choice: AdaScriptContractMode?) {
        guard choice == nil || !isBusy else {
            return
        }
        do {
            let url = try MobileAdaScriptProjectService.projectURL(for: projectID)
            var project = try ProjectSystem.loadProject(at: url)
            if let choice {
                project.build.adaScriptContracts = choice
                try ProjectSystem.saveProject(project, at: url)
            }
            policy = project.build.adaScriptContracts
            errorMessage = ""
        } catch { errorMessage = error.localizedDescription }
    }

    private func settingsButton(_ title: String, color: Color, showsChevron: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(L10n.tr(title)).font(.system(size: 15, weight: .semibold))
                Spacer()
                if showsChevron {
                    Text("\u{E5CC}").font(AdaEditorMaterialSymbolFont.font(size: 18))
                }
            }
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .frame(height: 46)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangleShape(cornerRadius: 12).fill(color))
        }
        .buttonStyle(DefaultButtonStyle())
    }
}
#endif
