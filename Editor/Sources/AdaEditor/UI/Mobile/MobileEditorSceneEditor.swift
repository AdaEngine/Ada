#if os(iOS) || os(Android)
@_spi(AdaEngine) import AdaEngine
import Foundation

struct MobileEditorSceneEditor: View {
    @Environment(\.theme) private var theme

    let document: EditorSceneDocument
    let projectRootURL: URL

    @State private var workbench: EditorWorkbenchViewModel
    @State private var inspectorViewModel = EditorInspectorSidebarViewModel()
    @State private var hierarchySearchActive = false

    init(document: EditorSceneDocument, projectRootURL: URL) {
        self.document = document
        self.projectRootURL = projectRootURL
        self._workbench = State(initialValue: EditorWorkbenchViewModel(
            openDocuments: [.scene(document)],
            activeDocumentID: document.id
        ))
    }

    private var currentDocument: EditorSceneDocument {
        workbench.activeSceneDocument ?? document
    }

    var body: some View {
        let active = currentDocument
        let assets = EditorViewModel.assetsDirectoryURL(for: projectRootURL, fileManager: .default)
        GeometryReader { geometry in
            let usableHeight = max(0, geometry.size.height)
            let tabsHeight: Float = 44
            let minimumHierarchyHeight: Float = hierarchySearchActive ? 256 : 124
            let viewportHeight = min(max(220, usableHeight * 0.65), max(0, usableHeight - tabsHeight - minimumHierarchyHeight))

            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    EditorHierarchySceneTabs(workbench: workbench, activeID: active.id, onSelect: workbench.selectDocument(id:))
                    Spacer(minLength: 0)
                    historyButton(redo: false, documentID: active.id)
                    historyButton(redo: true, documentID: active.id)
                }
                .frame(height: tabsHeight)
                EditorSceneViewportView(
                    document: active,
                    resourceRootURL: assets,
                    inspectorViewModel: inspectorViewModel,
                    playModeState: .editing,
                    playRuntime: nil,
                    onEntitySelected: nil,
                    onPlay: nil,
                    onStop: nil,
                    onDocumentChanged: { workbench.applySceneViewportEdit($0, base: active) }
                )
                .id(active.id)
                .frame(height: viewportHeight)
                .accessibilityIdentifier("AdaEditor.Mobile.Scene.Viewport")

                EditorSceneHierarchySidebar(
                    document: active,
                    presentation: .embedded,

                    onSelectEntity: { workbench.selectSceneEntity(documentID: active.id, entityID: $0) },
                    onToggleEntityExpanded: { workbench.toggleSceneEntityExpanded(documentID: active.id, entityID: $0) },
                    onAddEntity: { workbench.addSceneEntity(documentID: active.id, parentID: $0) },
                    onAddGroup: { workbench.addSceneGroup(documentID: active.id, parentID: $0) },
                    onSetEntityEnabled: { workbench.setSceneEntityEnabled(documentID: active.id, entityID: $0, isEnabled: $1) },
                    onOpenPrefab: { entityID in
                        try await workbench.openPrefabScene(documentID: active.id, entityID: entityID, projectRootURL: projectRootURL, resourceRootURL: assets)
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
                    onFilterActiveChange: { hierarchySearchActive = $0 }
                )
                .frame(height: max(0, usableHeight - viewportHeight - tabsHeight))
                .accessibilityIdentifier("AdaEditor.Mobile.Scene.Hierarchy")
            }
            .frame(width: geometry.size.width, height: usableHeight, alignment: .top)
        }
        .background(theme.editorColors.background)
        .onAppear {
            workbench.setDocumentEditedHandler { [weak workbench] documentID in
                _ = workbench?.saveSceneDocument(id: documentID)
            }
        }
        .accessibilityIdentifier("AdaEditor.Mobile.Scene.Editor")
    }

    private func historyButton(redo: Bool, documentID: String) -> some View {
        let history = redo ? workbench.sceneRedoHistory : workbench.sceneUndoHistory
        return EditorSceneToolbarButton(
            title: redo ? "Redo" : "Undo",
            symbol: redo ? "\u{E15A}" : "\u{E166}",
            identifier: redo ? "AdaEditor.Mobile.Scene.Redo" : "AdaEditor.Mobile.Scene.Undo",
            isEnabled: history[documentID]?.isEmpty == false,
            size: 44,
            showsTooltip: false
        ) {
            _ = workbench.performDocumentHistory(redo: redo)
        }
    }
}
#endif
