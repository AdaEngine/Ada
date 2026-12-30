@_spi(AdaEngine) import AdaEngine
import Foundation

/// A document's viewport is a sibling of the tab content, so changing panels keeps the camera.
struct MobileEditorSceneCanvas: View {
    let workspace: MobileEditorWorkspaceSession
    let play: () -> Void
    let inspect: () -> Void

    private var preparingViewport: Bool {
        #if os(Android)
        AndroidStudioScenePreparation.shared.pending != nil
        #else
        false
        #endif
    }

    @ViewBuilder
    var body: some View {
        if let model = workspace.workbench, let document = model.activeSceneDocument {
            if document.isLoading {
                EditorSceneLoadingProgressView(progress: .init(phase: .document))
            } else if preparingViewport {
                EditorSceneLoadingProgressView(progress: .init(phase: .resources))
            } else {
                EditorSceneViewportView(
                    document: document,
                    resourceRootURL: workspace.assets,
                    inspectorViewModel: workspace.inspector,
                    playModeState: .editing,
                    playRuntime: nil,
                    onEntitySelected: nil,
                    onPlay: play,
                    onStop: nil,
                    onDocumentChanged: { [weak model] edited in
                        model?.applySceneViewportEdit(edited, base: document)
                    },
                    onSceneInspectorRequested: inspect,
                    initialDisplayMode: workspace.viewport.displayMode,
                    mobileWorkspace: workspace
                )
                .id(document.id)
                .accessibilityIdentifier("AdaEditor.Mobile.Scene.Viewport")
            }
        }
    }
}

struct MobileEditorSceneEditor: View {
    @Environment(\.theme) private var theme
    let workspace: MobileEditorWorkspaceSession
    let openFiles: () -> Void
    @State private var confirmReload = false

    var body: some View {
        VStack(spacing: 6) {
            if let model = workspace.workbench, let scene = model.activeSceneDocument, let root = workspace.directory {
                GeometryReader { geometry in
                    let tabWidth = max(44, (geometry.size.width - 80) / 2)
                    HStack(spacing: 8) {
                        HStack(spacing: 2) {
                            section("Scene", properties: false, width: tabWidth)
                            section("Properties", properties: true, width: tabWidth)
                        }
                        .padding(3)
                        .background(CapsuleShape().fill(theme.editorColors.surface))
                        .overlay { CapsuleShape().stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false) }
                        if workspace.showsProperties {
                            action("Close", symbol: "\u{E5CD}", id: "CloseInspector") { workspace.showsProperties = false }
                        } else {
                            action("Add Entity", symbol: "\u{E145}", id: "AddEntity") {
                                model.addSceneEntity(documentID: scene.id, parentID: nil)
                            }
                            .disabled(scene.isLoading || scene.isReadOnly)
                        }
                    }
                    .padding(.horizontal, 10)
                }
                .frame(height: 50)
                if confirmReload {
                    Text(L10n.text("Unsaved edits will be replaced by the scene on disk."))
                        .font(.system(size: 14))
                        .foregroundColor(theme.editorColors.text)
                        .padding(.horizontal, 12)
                    HStack(spacing: 8) {
                        Button { confirmReload = false } label: {
                            Text(L10n.text("Cancel")).padding(.horizontal, 12).frame(height: 44)
                                .foregroundColor(theme.editorColors.text)
                                .background(CapsuleShape().fill(theme.editorColors.surface))
                        }
                        Button {
                            confirmReload = false
                            workspace.openScene(relativePath: scene.relativePath, discardingUnsavedEdits: true)
                        } label: {
                            Text(L10n.text("Reload scene")).padding(.horizontal, 12).frame(height: 44)
                                .foregroundColor(theme.editorColors.controlDestructive)
                                .background(CapsuleShape().fill(theme.editorColors.surface))
                        }
                    }
                    .font(.system(size: 14))
                    .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 22))
                } else if let error = workspace.problem ?? scene.errorMessage {
                    HStack(spacing: 8) {
                        Text(L10n.tr(error))
                            .font(.system(size: 13))
                            .foregroundColor(theme.editorColors.controlDestructive)
                            .lineLimit(3)
                        Spacer(minLength: 0)
                        action("Reload scene", symbol: "\u{E5D5}", id: "Reload") {
                            if scene.isDirty {
                                confirmReload = true
                            } else {
                                workspace.openScene(relativePath: scene.relativePath)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
                if confirmReload {
                    Spacer(minLength: 0)
                } else if workspace.showsProperties && scene.isLoading {
                    EditorSceneLoadingProgressView(progress: .init(phase: .document))
                    Spacer(minLength: 0)
                } else if workspace.showsProperties {
                    MobileEditorTransformInspector(
                        inspector: workspace.inspector,
                        isReadOnly: scene.isReadOnly,
                        showHierarchy: { workspace.showsProperties = false }
                    )
                } else {
                    hierarchy(workbench: model, active: scene, projectRootURL: root)
                        .accessibilityIdentifier("AdaEditor.Mobile.Scene.Hierarchy")
                }
            } else {
                Text(workspace.problem ?? L10n.text("Choose a scene in Files."))
                    .foregroundColor(theme.editorColors.muted)
                    .font(.system(size: 15))
                    .padding(12)
                Button(action: openFiles) {
                    Text(L10n.text("Files"))
                        .font(.system(size: 16))
                        .foregroundColor(.white)
                        .padding(.horizontal, 22)
                        .frame(height: 44)
                        .background(CapsuleShape().fill(theme.editorColors.blue))
                }
                .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 22))
                .accessibilityIdentifier("AdaEditor.Mobile.ChooseScene")
            }
        }
        .padding(.top, 8)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangleShape(cornerRadius: 22).fill(theme.editorColors.surfaceElevated))
        .accessibilityIdentifier("AdaEditor.Mobile.Scene.Editor")
        .onChange(of: workspace.workbench?.activeSceneDocument?.id) { _, _ in confirmReload = false }
    }

    private func section(_ title: String, properties: Bool, width: Float) -> some View {
        let active = workspace.showsProperties == properties
        return Button { workspace.showsProperties = properties } label: {
            Text(L10n.tr(title))
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(active ? theme.editorColors.controlInfo : theme.editorColors.text)
                .frame(width: width, height: 44)
                .background(CapsuleShape().fill(active ? theme.editorColors.blue.opacity(0.23) : .clear))
                .overlay {
                    if active {
                        CapsuleShape().stroke(theme.editorColors.controlInfo.opacity(0.5), lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                }
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 22))
        .accessibilityIdentifier(properties ? "AdaEditor.Mobile.Scene.Inspector" : "AdaEditor.Mobile.Scene.Scene")
    }

    private func action(_ title: String, symbol: String, id: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(symbol)
                .font(AdaEditorMaterialSymbolFont.font(size: 23))
                .foregroundColor(theme.editorColors.text)
                .frame(width: 44, height: 44)
                .glassEffect(.regular, in: .circle)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 22))
        .accessibilityLabel(L10n.tr(title))
        .accessibilityIdentifier("AdaEditor.Mobile.Scene.\(id)")
    }

    private func hierarchy(workbench: EditorWorkbenchViewModel, active: EditorSceneDocument, projectRootURL: URL) -> some View {
        EditorSceneHierarchySidebar(
            document: active,
            presentation: .embedded,
            showsHeader: false,
            touchSelection: true,
            onSelectEntity: { id in
                workbench.selectSceneEntity(documentID: active.id, entityID: id)
            },
            onToggleEntityExpanded: { workbench.toggleSceneEntityExpanded(documentID: active.id, entityID: $0) },
            onAddEntity: { workbench.addSceneEntity(documentID: active.id, parentID: $0) },
            onAddGroup: { workbench.addSceneGroup(documentID: active.id, parentID: $0) },
            onSetEntityEnabled: { workbench.setSceneEntityEnabled(documentID: active.id, entityID: $0, isEnabled: $1) },
            onOpenPrefab: { entityID in
                guard workspace.saveIfNeeded() else {
                    return
                }
                try await workbench.openPrefabScene(
                    documentID: active.id,
                    entityID: entityID,
                    projectRootURL: projectRootURL,
                    resourceRootURL: workspace.assets,
                    canActivate: { workbench.activeDocumentID == active.id && workspace.saveIfNeeded() }
                )
            },
            onSetEntityColor: { entityID, color in
                workbench.setSceneEntityColor(documentID: active.id, entityID: entityID, color: color)
            },
            onRenameEntity: { workbench.renameSceneEntity(documentID: active.id, entityID: $0, name: $1) },
            onDeleteEntity: { workbench.deleteSceneEntity(documentID: active.id, entityID: $0) },
            onDuplicateEntity: { workbench.duplicateSceneEntity(documentID: active.id, entityID: $0) },
            onCopyEntity: { workbench.copySceneEntity(documentID: active.id, entityID: $0) },
            onPasteEntity: { workbench.pasteSceneEntity(documentID: active.id, parentID: $0) },
            onReparentEntity: { workbench.reparentSceneEntity(documentID: active.id, entityID: $0, parentID: $1) },
            onFilterActiveChange: { _ in }
        )
    }
}

struct MobileSceneControls: View {
    @Environment(\.theme) private var theme
    let workspace: MobileEditorWorkspaceSession
    let tool: EditorSceneViewportTool
    let displayMode: EditorSceneViewportDisplayMode
    let loading: Bool
    let select: (EditorSceneViewportTool) -> Void
    let selectDisplayMode: (EditorSceneViewportDisplayMode) -> Void
    let focus: () -> Void
    let play: () -> Void
    let options: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 0) {
                    history(redo: false)
                    history(redo: true)
                }
                .glassEffect(.regular, in: .capsule)
                if let title = workspace.workbench?.activeSceneDocument?.title {
                    Text(title)
                        .font(.system(size: 14))
                        .lineLimit(1)
                        .foregroundColor(theme.editorColors.text)
                        .padding(.horizontal, 6)
                        .frame(height: 44)
                        .glassEffect(.regular, in: .capsule)
                        .accessibilityLabel(title)
                        .frame(minWidth: 0, maxWidth: .infinity)
                } else {
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    displayModeButton
                    control("Play", symbol: "\u{E037}", selected: true, action: play)
                        .disabled(loading)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                ForEach([EditorSceneViewportTool.translate, .rotate, .scale], id: \.self) { item in
                    control(item.rawValue, symbol: item.symbol, selected: item == tool) {
                        select(item)
                    }
                    .disabled(loading || workspace.workbench?.activeSceneDocument?.isReadOnly != false)
                }
                control("Focus selection", symbol: "\u{E3B4}", action: focus)
                    .disabled(workspace.inspector.selectedEntity == nil)
                control("More", symbol: "\u{E5D4}", action: options)
            }
            .padding(4)
            .background(CapsuleShape().fill(theme.editorColors.surfaceElevated.opacity(0.65)))
            .glassEffect(.regular, in: .capsule)
            .overlay { CapsuleShape().stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var displayModeButton: some View {
        let target: EditorSceneViewportDisplayMode = displayMode == .twoD ? .threeD : .twoD
        let title = L10n.tr(target.rawValue)
        let label = L10n.text("Switch to \(title) view")
        return Button {
            selectDisplayMode(target)
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(loading ? theme.editorColors.muted : theme.editorColors.text)
                .frame(width: 44, height: 44)
                .background(Circle().fill(theme.editorColors.surfaceElevated.opacity(0.82)))
                .glassEffect(.regular, in: .circle)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 22))
        .disabled(loading)
        .accessibilityLabel(label)
        .accessibilityIdentifier("AdaEditor.Mobile.Scene.DisplayMode")
        .editorCommandHelp(label, localizesTitle: false, anchor: .bottomTrailing, offset: 44)
    }

    private func history(redo: Bool) -> some View {
        let model = workspace.workbench
        let history = redo ? model?.sceneRedoHistory : model?.sceneUndoHistory
        let enabled = model?.activeSceneDocument.map { history?[$0.id]?.isEmpty == false } ?? false
        return control(redo ? "Redo" : "Undo", symbol: redo ? "\u{E15A}" : "\u{E166}") {
            _ = model?.performDocumentHistory(redo: redo)
        }
        .disabled(!enabled)
    }

    private func control(_ title: String, symbol: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol)
                .font(AdaEditorMaterialSymbolFont.font(size: 22))
                .foregroundColor(theme.editorColors.text)
                .frame(width: 44, height: 44)
                .background(Circle().fill(selected ? theme.editorColors.blue : .clear))
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 22))
        .accessibilityLabel(L10n.tr(title))
        .accessibilityIdentifier("AdaEditor.Mobile.Scene.\(title)")
        .editorCommandHelp(title, offset: 44)
    }
}
