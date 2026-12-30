@_spi(AdaEngine) import AdaEngine
import Foundation
#if canImport(UIKit)
import UIKit
#endif

struct MobileEditorProjectsScreen: View {
    @Environment(\.theme) private var theme
    let projects: [MobileEditorProject]
    let projectDirectory: (UUID) -> URL?
    @Binding var searching: Bool
    let create: () -> Void
    let open: (MobileEditorProject) -> Void
    @State private var query = ""

    var body: some View {
        let matches = MobileEditorProject.library(projects, matching: searching ? query : "")
        GeometryReader { geometry in
            let columns = max(1, Int((geometry.size.width - 22) / 160))
            MobileEditorPageScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if searching {
                        search
                    } else {
                        HStack(spacing: 8) {
                            Text(L10n.text("Projects"))
                                .font(MobileEditorFont.navigationFont(size: 30))
                                .foregroundColor(theme.editorColors.text)
                            Spacer(minLength: 0)
                            if !projects.isEmpty { newGame }
                        }
                    }
                    if let featured = matches.first {
                        featuredCard(featured, height: min(320, max(180, geometry.size.height * 0.39)))
                        Grid(columns: columns, horizontalSpacing: 14, verticalSpacing: 20) {
                            ForEach(Array(matches.dropFirst())) { project in
                                projectCard(project)
                            }
                        }
                        .accessibilityIdentifier("AdaEditor.Mobile.ProjectGrid")
                    } else {
                        if projects.isEmpty {
                            MobileLibraryState(
                                .projects,
                                title: L10n.text("Create your first game"),
                                detail: L10n.text("Tell Ada your idea or start with an empty scene."),
                                viewport: geometry.size
                            ) {
                                MobileLibraryAction(label: L10n.text("New game"), symbol: "\u{E145}", primary: true, action: create)
                                    .accessibilityIdentifier("AdaEditor.Mobile.CreateGame")
                            }
                            .frame(minHeight: max(0, geometry.size.height - 196))
                        } else {
                            MobileLibraryState(
                                .search,
                                title: L10n.text("No results"),
                                detail: L10n.text("Try another name or clear the search."),
                                viewport: geometry.size
                            ) {
                                MobileLibraryAction(label: L10n.text("Clear search")) { query = "" }
                                    .accessibilityIdentifier("AdaEditor.Mobile.ClearSearch")
                            }
                            .frame(minHeight: max(0, geometry.size.height - 196))
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 28)
            }
            .background(theme.editorColors.background)
        }
        .onChange(of: searching) { _, visible in
            if !visible { query = "" }
        }
    }

    private var newGame: some View {
        Button(action: create) {
            HStack(spacing: 5) {
                Text("\u{E145}").font(AdaEditorMaterialSymbolFont.font(size: 21))
                Text(L10n.text("New game")).font(.system(size: 15))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(CapsuleShape().fill(theme.editorColors.blue))
            .glassEffect(.regular.tint(theme.editorColors.blue.opacity(0.35)), in: .capsule)
        }
        .buttonStyle(DefaultButtonStyle())
        .accessibilityIdentifier("AdaEditor.Mobile.CreateGame")
    }

    private var search: some View {
        HStack(spacing: 10) {
            Text("\u{E8B6}").font(AdaEditorMaterialSymbolFont.font(size: 22))
            TextField(L10n.text("Search projects"), text: $query)
                .textFieldStyle(PlainTextFieldStyle())
                .font(.system(size: 16))
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityLabel(L10n.text("Search projects"))
                .accessibilityIdentifier("AdaEditor.Mobile.ProjectSearch")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Text("\u{E5CD}").font(AdaEditorMaterialSymbolFont.font(size: 20)).frame(width: 44, height: 44)
                }
                .accessibilityLabel(L10n.text("Clear search"))
            }
        }
        .foregroundColor(theme.editorColors.text)
        .padding(.horizontal, 12)
        .frame(height: 48)
        .background(RoundedRectangleShape(cornerRadius: 16).fill(theme.editorColors.surfaceElevated))
        .overlay {
            RoundedRectangleShape(cornerRadius: 16).stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false)
        }
    }

    private func featuredCard(_ project: MobileEditorProject, height: Float) -> some View {
        Button { open(project) } label: {
            ZStack(anchor: .bottomLeading) {
                MobileEditorProjectPreviewImage(directory: projectDirectory(project.id), height: height)
                LinearGradient(colors: [.clear, Color.black.opacity(0.86)], startPoint: .top, endPoint: .bottom)
                    .frame(height: min(height, 128))
                HStack(spacing: 10) {
                    caption(project, featured: true)
                    Spacer(minLength: 0)
                    Text("\u{E5CC}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 24))
                        .foregroundColor(.white)
                        .frame(width: 46, height: 46)
                        .glassEffect(.regular, in: .circle)
                }.padding(18)
            }
            .frame(height: height)
            .mask(RoundedRectangleShape(cornerRadius: 24))
        }
        .buttonStyle(DefaultButtonStyle())
        .accessibilityIdentifier("AdaEditor.Mobile.Project.\(project.id)")
    }

    private func projectCard(_ project: MobileEditorProject) -> some View {
        Button { open(project) } label: {
            VStack(alignment: .leading, spacing: 10) {
                MobileEditorProjectPreviewImage(directory: projectDirectory(project.id), height: 132)
                caption(project, featured: false)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(DefaultButtonStyle())
        .accessibilityIdentifier("AdaEditor.Mobile.Project.\(project.id)")
    }

    private func caption(_ project: MobileEditorProject, featured: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(project.title)
                .font(MobileEditorFont.navigationFont(size: featured ? 28 : 19))
                .lineLimit(2)
                .foregroundColor(.white)
            if let date = project.lastOpenedAt {
                Text(DateFormatter.localizedString(from: date, dateStyle: .short, timeStyle: .short))
                    .font(.system(size: 13))
                    .foregroundColor(featured ? .white : theme.editorColors.muted)
            }
        }
    }
}

#if os(iOS) || os(Android)
struct MobileEditorSettingsScreen: View {
    @Environment(\.theme) private var theme
    @State private var sloppyLogo: Image?
    let agentStatus: String?
    let configureAgent: () -> Void

    var body: some View {
        MobileEditorPageScrollView {
            VStack(alignment: .leading, spacing: 22) {
                EditorLanguageSettings()
                EditorCloudSettingsView()
                Button(action: configureAgent) {
                    settingsRow("Agent", detail: agentSettingsSummary, showsChevron: true)
                }
                .buttonStyle(DefaultButtonStyle())
                .accessibilityIdentifier("AdaEditor.Mobile.ConfigureAgent")

                HStack(spacing: 10) {
                    if let sloppyLogo {
                        sloppyLogo
                            .resizable()
                            .scaledToFit()
                            .frame(width: 28, height: 28)
                    }
                    Text(L10n.text("Power by Sloppy"))
                        .font(MobileEditorFont.font(size: 13))
                        .foregroundColor(theme.editorColors.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 10)
                .accessibilityIdentifier("AdaEditor.Mobile.SloppyBranding")
                .onAppear {
                    guard sloppyLogo == nil,
                          let url = Bundle.editor.url(forResource: "sloppy_logo", withExtension: "png", subdirectory: "Assets/Icons") else {
                        return
                    }
                    sloppyLogo = try? Image(contentsOf: url)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 24)
            .padding(.bottom, 28)
        }
        .background(theme.editorColors.background)
    }

    private func settingsRow(_ title: String, detail: String, showsChevron: Bool = false) -> some View {
        MobileEditorCard {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.tr(title))
                        .font(MobileEditorFont.font(size: 16))
                        .foregroundColor(theme.editorColors.text)
                    Text(L10n.tr(detail))
                        .font(MobileEditorFont.font(size: 13))
                        .foregroundColor(theme.editorColors.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if showsChevron {
                    Text("\u{E5CC}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 18))
                        .foregroundColor(theme.editorColors.muted)
                }
            }
            .padding(17)
        }
    }

    private var agentSettingsSummary: String {
        let credentials = MobileSloppyCredentialStore.load()
        if credentials?.provider != .api, MobileCodexCredentialStore.load() != nil {
            return credentials?.model.isEmpty == false ? "Codex · \(credentials?.model ?? "")" : "Codex connected · Choose a model"
        }
        if let credentials, !credentials.apiKey.isEmpty {
            return credentials.model.isEmpty ? "OpenAI API key saved" : "\(credentials.model) configured"
        }
        if let agentStatus, !agentStatus.isEmpty {
            return agentStatus
        }
        return "Use Ada AI with Cloud Pro, Codex, or your own API key"
    }
}

#endif
