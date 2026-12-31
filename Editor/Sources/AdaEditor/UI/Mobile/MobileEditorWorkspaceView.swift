@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import AdaUtils
import Foundation

enum MobileEditorWorkspaceTab: Hashable {
    case build
    case files
    case scene
    case play
}

struct MobileEditorWorkspaceView: View {
    @Environment(\.theme) private var theme
    @Environment(\.navigationBarContentInset) private var navigationBarContentInset
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.navigationContentSideInsets) private var navigationSideInsets
    @Environment(\.navigationBarControlsAxis) private var navigationControlsAxis
    @Environment(\.deviceHinge) private var deviceHinge
    @Environment(\.reservedRegions) private var reservedRegions
    @Environment(\.displaySafeAreaInsets) private var displaySafeAreaInsets
    @Environment(\.keyboardSafeAreaInset) private var keyboardSafeAreaInset
    @Binding var selection: MobileEditorWorkspaceTab
    let workspace: MobileEditorWorkspaceSession
    @Binding var promptDraft: String
    let isComposerPresented: Bool
    let pendingAttachments: [URL]
    let chatEvents: [EditorAgentEvent]
    let sessionID: String
    var a2uiPresentation: EditorAgentA2UIPresentation?
    let previousSession: MobileEditorChatSessionReference?
    let resumePreviousSession: () -> Void
    let agentStatus: String?
    let agentActivityState: EditorAgentActivityState
    let agentActivityID: String?
    let preparePlay: () -> Void
    let onOpenFile: (String) -> Void
    let openPrompt: () -> Void
    let openVoice: () -> Void
    let embeddedRuntime: EditorAdaScriptProjectRuntimeSession?
    let prepareEmbeddedPlay: () -> Void
    let topAccessory: AnyView
    let inlineComposer: AnyView

    // A navigation transition moves the entire workspace. Only a physical
    // division or a tabletop hinge depends on the window-relative position.
    private func workspaceGeometry<Content: View>(
        @ViewBuilder content: @escaping (Size, ViewReservedRegion?, Float) -> Content
    ) -> GeometryReader<Content> {
        if deviceHinge?.status == .partiallyOpen || reservedRegions.contains(where: { $0.isActive && $0.kind == .division }) {
            return GeometryReader { proxy in
                content(proxy.size, proxy.reservedRegions(kind: .division).first, proxy.frame(in: .global).minY)
            }
        }
        return GeometryReader(projecting: { $0 }) { size in content(size, nil, 0) }
    }

    var body: some View {
        workspaceGeometry { size, physicalDivision, originY in
            let contentWidth = max(0, size.width - navigationSideInsets.leading - navigationSideInsets.trailing)
            let physicalContentHeight = size.height + keyboardSafeAreaInset
            let tabletop = deviceHinge?.status == .partiallyOpen && physicalContentHeight > contentWidth
            // The keyboard covers the game pane; it must not change the device's posture layout.
            let side = navigationControlsAxis == .vertical
            // With a horizontal fold the tab row belongs entirely to the upper pane.
            let barHeight: Float = side || tabletop || keyboardSafeAreaInset > 0 ? 0 : MobileEditorNavigation.rowHeight
            let top = navigationBarContentInset
            let height = (tabletop ? physicalContentHeight : size.height) - top - barHeight
            let contentSize = Size(width: contentWidth, height: max(0, height))
            let nativeDivision = physicalDivision.map { region in
                ViewReservedRegion(
                    id: region.id,
                    kind: region.kind,
                    frame: Rect(
                        x: region.frame.minX - navigationSideInsets.leading,
                        y: region.frame.minY - top,
                        width: region.frame.width,
                        height: region.frame.height
                    ),
                    margins: region.margins,
                    isActive: region.isActive
                )
            }
            // UIKit can omit division regions during a partial fold. Preserve the
            // physical display midpoint even when the host consumes its top safe area.
            let fallbackDivision: ViewReservedRegion? = if tabletop {
                ViewReservedRegion(
                    id: "workspace-hinge",
                    kind: .division,
                    frame: Rect(
                        x: 0,
                        y: (physicalContentHeight + displaySafeAreaInsets.bottom - originY) * 0.5 - top,
                        width: contentSize.width,
                        height: 0
                    ),
                    margins: EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0)
                )
            } else { nil }
            let division = nativeDivision ?? fallbackDivision
            let editing = selection == .scene && workspace.workbench != nil
            let layout = MobileEditorWorkspaceLayout(
                size: contentSize,
                horizontalSizeClass: horizontalSizeClass,
                division: division,
                hinge: deviceHinge,
                editing: editing,
                properties: workspace.showsProperties,
                keyboard: keyboardSafeAreaInset
            )
            let onDuo = layout.isExpanded && (horizontalSizeClass == .regular || layout.stacked)
            let filesBesideChat = onDuo && selection == .files
            // The navigation rail belongs at the outer edge even when the device is rotated.
            let mirror = side && navigationSideInsets.leading > navigationSideInsets.trailing && layout.isExpanded && !layout.stacked
            let viewport = mirror ? layout.controls : layout.viewport
            let context = mirror ? layout.viewport : layout.controls
            let canvasVisible = editing || (layout.isExpanded && (workspace.workbench != nil || filesBesideChat || workspace.showsGame))
            let gameVisible = onDuo && selection == .build && workspace.showsGame
            let panel = canvasVisible || layout.stacked ? context : Rect(origin: .zero, size: contentSize)
            // Only a side rail needs to extend across the physical display insets.
            // A bottom row follows the same safe origin as the viewport.
            let railInsets = side ? navigationSideInsets.leading + navigationSideInsets.trailing : 0
            let panelOrigin = panel.minX + (side ? 0 : navigationSideInsets.leading)
            ZStack(anchor: .topLeading) {
                Color.clear.frame(width: size.width, height: size.height)
                    .allowsHitTesting(false)
                activeContent(expanded: layout.isExpanded, filesBesideChat: filesBesideChat)
                    .id("workspace-content")
                    .frame(
                        width: panel.width + railInsets,
                        height: panel.height + (layout.stacked ? 0 : barHeight)
                    )
                    .offset(x: panelOrigin, y: panel.minY + top)
                if canvasVisible && !gameVisible {
                    scenePane(files: filesBesideChat, offersPreview: onDuo && selection == .build)
                        .frame(width: viewport.width, height: viewport.height)
                        .mask(RoundedRectangleShape(cornerRadius: 20))
                        .offset(x: viewport.minX + navigationSideInsets.leading, y: viewport.minY + top)
                }
                // Removing SceneView destroys its world. Keep the same host when the cover replaces the inner display.
                if workspace.showsGame, let embeddedRuntime {
                    MobileEditorDuoGamePane(
                        runtime: embeddedRuntime,
                        visible: gameVisible,
                        fullscreen: preparePlay,
                        returnToScene: {
                            workspace.showsGame = false
                            selection = .scene
                        }
                    )
                    .id("mobile-game")
                    .frame(width: gameVisible ? viewport.width : 1, height: gameVisible ? viewport.height : 1)
                    .mask(RoundedRectangleShape(cornerRadius: 20))
                    .offset(x: viewport.minX + navigationSideInsets.leading, y: viewport.minY + top)
                    .opacity(gameVisible ? 1 : 0)
                    .disabled(!gameVisible)
                    .allowsHitTesting(gameVisible)
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .mask(RectangleShape())
        .background(theme.editorColors.background)
        .onChange(of: workspace.problem) { _, problem in
            if problem != nil, workspace.workbench?.activeSceneDocument?.sceneModel == nil {
                selection = .build
            }
        }
        .overlay {
            EditorAgentActivityOverlay(state: agentActivityState, activityID: agentActivityID)
        }
    }

    @ViewBuilder
    private func scenePane(files: Bool, offersPreview: Bool) -> some View {
        if files {
            MobileEditorFilesScreen(directory: workspace.directory, onOpenFile: onOpenFile)
        } else if workspace.workbench != nil {
            MobileEditorSceneCanvas(
                workspace: workspace,
                play: preparePlay,
                inspect: {
                    workspace.showsProperties = true
                    selection = .scene
                }
            )
            .overlay(anchor: .topLeading) {
                if offersPreview {
                    Button(action: prepareEmbeddedPlay) {
                        Text(L10n.text("Game preview"))
                            .font(.system(size: 13))
                            .foregroundColor(theme.editorColors.text)
                            .padding(.horizontal, 12)
                            .frame(height: 44)
                            .glassEffect(.regular, in: .capsule)
                    }
                    .padding(.top, 62)
                    .padding(.leading, 12)
                    .accessibilityIdentifier("AdaEditor.Duo.ShowGame")
                }
            }
        } else {
            MobileEditorSceneEditor(workspace: workspace, openFiles: { selection = .files })
        }
    }

    @ViewBuilder
    private func activeContent(expanded: Bool, filesBesideChat: Bool) -> some View {
        TabView(selection: Binding(
            get: { selection },
            set: { tab in
                if tab == .play {
                    preparePlay()
                } else {
                    if tab == .scene { workspace.showsGame = false }
                    selection = tab
                }
            }
        )) {
            Tab(L10n.text("Ada AI"), value: MobileEditorWorkspaceTab.build) {
                assistant(expanded: expanded)
            }
            Tab(L10n.text("Files"), value: MobileEditorWorkspaceTab.files) {
                if filesBesideChat {
                    assistant(expanded: true)
                } else {
                    MobileEditorFilesScreen(directory: workspace.directory, onOpenFile: onOpenFile)
                }
            }
            Tab(L10n.text("Scene"), value: MobileEditorWorkspaceTab.scene) {
                MobileEditorSceneEditor(workspace: workspace, openFiles: { selection = .files })
            }
            if navigationControlsAxis != .vertical {
                Tab(L10n.text("Play"), value: MobileEditorWorkspaceTab.play) {
                    EmptyView()
                }
            }
        }
        .tabViewPosition(.automatic)
        .tabViewStyle(MobileEditorNavigation(sideStyle: LiquidGlassTabBarStyle(
            backgroundColor: theme.editorColors.surface.opacity(0.12),
            borderColor: theme.editorColors.border,
            selectedColor: theme.editorColors.text,
            unselectedColor: theme.editorColors.muted,
            symbols: [
                L10n.text("Ada AI"): "\u{E65F}",
                L10n.text("Files"): "\u{E2C7}",
                L10n.text("Scene"): "\u{E53B}",
                L10n.text("Play"): "\u{E037}"
            ],
            symbolFont: AdaEditorMaterialSymbolFont.font(size: 22),
            labelFont: .system(size: 11),
            bottomPadding: 6,
            sideControlsClearance: 248
        )))
    }

    private func assistant(expanded: Bool) -> some View {
        VStack(spacing: 0) {
            if let error = workspace.problem {
                Text(L10n.tr(error)).font(.system(size: 13)).foregroundColor(theme.editorColors.controlDestructive)
                    .padding(.horizontal, 16).lineLimit(3)
            }
            if let previousSession {
                Button(action: resumePreviousSession) {
                    HStack(spacing: 7) {
                        Text("\u{E5C4}").font(AdaEditorMaterialSymbolFont.font(size: 17))
                        Text(L10n.text("Back to \(previousSession.title)"))
                            .font(.system(size: 13)).lineLimit(1)
                    }
                    .foregroundColor(theme.editorColors.text)
                    .padding(.horizontal, 12)
                    .frame(height: 44)
                    .glassEffect(.regular, in: .capsule)
                }
                .buttonStyle(DefaultButtonStyle())
                .disabled(agentActivityState == .working)
                .accessibilityIdentifier("AdaEditor.Mobile.BackToSession")
            }
            MobileEditorBuildScreen(
                promptDraft: _promptDraft,
                isComposerPresented: isComposerPresented,
                attachmentURLs: pendingAttachments,
                chatEvents: chatEvents,
                sessionID: sessionID,
                openChange: { path in
                    guard let relative = workspace.projectPath(for: path) else {
                        return false
                    }
                    onOpenFile(relative)
                    return true
                },
                a2uiPresentation: a2uiPresentation,
                agentStatus: agentStatus,
                isWorking: agentActivityState == .working,
                openPrompt: openPrompt,
                openVoice: openVoice,
                inlineComposer: expanded ? inlineComposer : nil,
                topAccessory: navigationControlsAxis == .vertical ? nil : topAccessory
            )
        }
    }
}
struct MobileEditorLocalDestination: View {
    @Environment(\.theme) private var theme
    var compact = false

    var body: some View {
        DropDown(
            selection: .constant("local"),
            options: [.init(label: L10n.tr("This device"), value: "local")],
            identifier: "AdaEditor.Mobile.RunDestination"
        ) {
            HStack(spacing: 4) {
                Text("\u{E324}").font(AdaEditorMaterialSymbolFont.font(size: 19))
                if !compact {
                    Text(L10n.tr("This device")).font(MobileEditorFont.font(size: 12)).lineLimit(1)
                }
                Text("\u{E5CF}").font(AdaEditorMaterialSymbolFont.font(size: 14))
            }
            .foregroundColor(theme.editorColors.text)
            .padding(.horizontal, compact ? 3 : 8)
            .frame(minWidth: 44, minHeight: 44)
            .background(RoundedRectangleShape(cornerRadius: 8).fill(theme.editorColors.surface))
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
        .accessibilityLabel(L10n.tr("Run Destination"))
    }
}

struct MobileEditorBuildScreen: View {
    @Environment(\.theme) private var theme
    @State private var missingFile = false
    @Binding var promptDraft: String
    let isComposerPresented: Bool
    let attachmentURLs: [URL]
    let chatEvents: [EditorAgentEvent]
    let sessionID: String
    let openChange: @MainActor @Sendable (String) -> Bool
    var a2uiPresentation: EditorAgentA2UIPresentation?
    let agentStatus: String?
    let isWorking: Bool
    let openPrompt: () -> Void
    let openVoice: () -> Void
    var inlineComposer: AnyView?
    var topAccessory: AnyView?

    var body: some View {
        GeometryReader { geometry in
            ZStack(anchor: .bottom) {
                if chatEvents.isEmpty {
                    VStack(spacing: 24) {
                        if geometry.size.height >= 340 {
                            Text(L10n.text("What would you like\nto create today?"))
                                .font(MobileEditorFont.font(size: 25))
                                .foregroundColor(theme.editorColors.text)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, inlineComposer == nil ? 100 : 0)
                    VStack(spacing: 6) {
                        if let agentStatus {
                            Text(agentStatus).font(.system(size: 13)).foregroundColor(theme.editorColors.muted).lineLimit(3)
                        }
                        composer
                            .frame(width: max(0, geometry.size.width - 32))
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                    }
                } else {
                    let changes = EditorAgentSessionChanges.files(in: chatEvents)
                    transcript(hasChanges: !changes.isEmpty)
                    LinearGradient(
                        colors: [theme.editorColors.background.opacity(0), theme.editorColors.background.opacity(0.35)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 240)
                    .allowsHitTesting(false)
                    VStack(spacing: 8) {
                        if missingFile {
                            Button { missingFile = false } label: {
                                HStack(spacing: 8) {
                                    Text(L10n.text("File not found")).font(.system(size: 14))
                                    Text("\u{E5CD}").font(AdaEditorMaterialSymbolFont.font(size: 20))
                                }
                                .foregroundColor(theme.editorColors.text)
                                .padding(.horizontal, 12)
                                .frame(height: 44)
                                .background(CapsuleShape().fill(theme.editorColors.surface))
                            }
                            .accessibilityLabel(L10n.text("File not found") + ". " + L10n.text("Close"))
                        } else if !changes.isEmpty {
                            changedFiles(changes, width: max(44, geometry.size.width - 32))
                        }
                        if let agentStatus {
                            HStack(spacing: 6) {
                                if isWorking {
                                    Circle().fill(theme.editorColors.blue).frame(width: 6, height: 6)
                                }
                                Text(agentStatus)
                            }
                                .font(MobileEditorFont.font(size: 11))
                                .foregroundColor(theme.editorColors.muted)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if isWorking {
                            Text(L10n.text("You can switch screens while Ada works."))
                                .font(.system(size: 11))
                                .foregroundColor(theme.editorColors.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        composer
                            .frame(width: max(0, min(620, geometry.size.width - 32)))
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(anchor: .topLeading) {
            if topAccessory != nil || inlineComposer != nil {
                HStack(spacing: 8) {
                    Text("\u{E65F}").font(AdaEditorMaterialSymbolFont.font(size: 20)).foregroundColor(theme.editorColors.blue)
                    Text(L10n.text("Ada AI")).font(MobileEditorFont.navigationFont(size: 18)).foregroundColor(theme.editorColors.text)
                    Spacer(minLength: 8)
                    if let topAccessory { topAccessory }
                }
                .padding(.horizontal, 16)
                .frame(height: 44)
                .accessibilityIdentifier("AdaEditor.Duo.AgentHeader")
            }
        }
        .onChange(of: sessionID) { _, _ in missingFile = false }
    }

    private func changedFiles(_ changes: [EditorAgentChangedFile], width: Float) -> some View {
        let itemWidth = changes.count == 1 ? width : max(44, min(240, width - 36))
        return ScrollView(.horizontal, showsIndicators: false, respectsSafeArea: false) {
            HStack(spacing: 8) {
                ForEach(changes) { change in
                    Button { missingFile = !openChange(change.path) } label: {
                        HStack(spacing: 8) {
                            Text("\u{E873}").font(AdaEditorMaterialSymbolFont.font(size: 19))
                            Text(change.title).font(MobileEditorFont.font(size: 13)).lineLimit(1)
                            Spacer(minLength: 0)
                            Text("\u{E5CC}").font(AdaEditorMaterialSymbolFont.font(size: 19))
                        }
                        .foregroundColor(theme.editorColors.controlInfo)
                        .padding(.horizontal, 12)
                        .frame(width: itemWidth, height: 44)
                        .background(RoundedRectangleShape(cornerRadius: 14).fill(theme.editorColors.surface))
                    }
                    .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 14))
                    .accessibilityLabel(change.path)
                    .accessibilityIdentifier("AdaEditor.Mobile.ChangedFile.\(change.id)")
                }
            }
        }
        .frame(width: width, height: 44)
    }

    @ViewBuilder
    private var composer: some View {
        if let inlineComposer { inlineComposer } else { promptLauncher }
    }

    private func transcript(hasChanges: Bool) -> some View {
        var transcript = EditorAgentTranscript(events: chatEvents, sessionID: sessionID)
        transcript.a2uiPresentation = a2uiPresentation
        transcript.openProjectLink = { link in
            guard link.scheme == nil, link.host == nil, link.query == nil, !link.path.isEmpty,
                  !link.path.hasPrefix("/"), !link.path.contains("\\") else {
                return
            }
            missingFile = !openChange(link.path)
        }
        let changeInset: Float = hasChanges ? 52 : 0
        transcript.contentInsets = EdgeInsets(
            top: topAccessory != nil || inlineComposer != nil ? 52 : 0,
            leading: 16,
            bottom: changeInset + (inlineComposer != nil ? 180 : (agentStatus == nil ? 220 : 260)),
            trailing: 16
        )
        transcript.scrollRespectsSafeArea = false
        transcript.scrollExtendsUnderNavigationBar = false
        return transcript
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    private var promptLauncher: some View {
        MobileEditorPromptLauncher(
            promptDraft: _promptDraft,
            placeholder: L10n.text("What should change in the game?"),
            attachmentURLs: attachmentURLs,
            openPrompt: openPrompt,
            openVoice: openVoice
        )
        .opacity(isComposerPresented ? 0 : 1)
        .allowsHitTesting(!isComposerPresented)
    }
}

private struct MobileEditorPromptLauncher: View {
    @Environment(\.theme) private var theme
    @Binding var promptDraft: String
    let placeholder: String
    let attachmentURLs: [URL]
    let openPrompt: () -> Void
    let openVoice: () -> Void

    var body: some View {
        EditorAgentComposerSurface(
            cornerRadius: 24,
            horizontalInset: 18,
            topInset: 14,
            bottomInset: 12,
            usesGlass: true
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Button(action: openPrompt) {
                    Text(hasDraft ? promptDraft : placeholder)
                        .font(.system(size: 16))
                        .foregroundColor(hasDraft ? theme.editorColors.text : theme.editorColors.muted)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(minHeight: 44)
                }
                .buttonStyle(DefaultButtonStyle())
                .accessibilityIdentifier("AdaEditor.Mobile.OpenPrompt")
                if !attachmentURLs.isEmpty {
                    MobileEditorAttachmentPreviews(urls: attachmentURLs)
                }
                HStack(spacing: 18) {
                    Button(action: openPrompt) {
                        Text("\u{E145}")
                            .font(AdaEditorMaterialSymbolFont.font(size: 25))
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(theme.editorColors.background.opacity(0.5)))
                    }
                    .accessibilityLabel(L10n.text("Add attachment"))
                    .accessibilityIdentifier("AdaEditor.Mobile.OpenPromptAttachments")
                    Spacer()
                    Button(action: openVoice) {
                        Text("\u{E029}")
                            .font(AdaEditorMaterialSymbolFont.font(size: 23))
                            .frame(width: 44, height: 44)
                            .glassEffect(.regular, in: .circle)
                    }
                    .buttonStyle(DefaultButtonStyle())
                    .accessibilityLabel(L10n.text("Voice input"))
                    .accessibilityIdentifier("AdaEditor.Mobile.OpenVoice")
                }
                .foregroundColor(theme.editorColors.text)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity)
    }

    private var hasDraft: Bool { !promptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

struct MobileEditorPlayEmptyScreen: View {
    @Environment(\.theme) private var theme
    let message: String?
    let showBuild: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 21) {
            MobileEditorSectionHeading(eyebrow: "Play", title: "Your game will appear here")
            Text(message ?? L10n.text("Build a valid AdaScript project to see it here."))
                .font(MobileEditorFont.font(size: 15))
                .foregroundColor(theme.editorColors.muted)
            MobileEditorPrimaryButton(title: "Go to Build", action: showBuild)
        }
        .padding(.horizontal, 22)
        .padding(.top, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.editorColors.background)
    }
}
