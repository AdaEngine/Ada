@_spi(AdaEngine) import AdaEngine
import Foundation

struct EditorSceneDocumentEditor: View {
    static let hierarchyWidth: Float = 220

    let document: EditorSceneDocument
    let workbench: EditorWorkbenchViewModel
    let resourceRootURL: URL?
    var projectRootURL: URL?
    let uiCatalog: UICatalog
    let inspectorViewModel: EditorInspectorSidebarViewModel
    let playModeState: EditorPlayModeState
    var trackedScenePlay: EditorTrackedScenePlay?
    let playRuntime: EditorScenePlayRuntime?
    let onEntitySelected: (() -> Void)?
    var onSceneInspectorRequested: (() -> Void)?
    let onPlay: (() -> Void)?
    let onStop: (() -> Void)?
    var annotationAgent: EditorAgentViewModel?
    var onAnnotationAdded: (() -> Void)?
    var isActive = true

    private var compact: Bool { AdaEngineStyleLayoutSpec.usesCompactWorkspace }
    @State private var preferredHierarchyWidth: Float = {
        let saved = UserDefaults.standard.float(forKey: "AdaEditor.SceneHierarchy.Width")
        return saved > 0 ? saved : Self.hierarchyWidth
    }()
    @State private var hierarchyDragStart: Float?

    var body: some View {
        if document.isLoading {
            EditorSceneLoadingProgressView(progress: .init(phase: .document))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .accessibilityIdentifier("AdaEditor.SceneDocument.Loading")
        } else {
            loadedScene
        }
    }

    private var loadedScene: some View {
        EditorScenePanelsLayout(preferredWidth: preferredHierarchyWidth, compact: compact) {
            sceneHierarchy
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .accessibilityIdentifier("AdaEditor.SceneEditor.HierarchyPanel")
            EditorSceneViewportView(
                document: document,
                resourceRootURL: resourceRootURL,
                uiCatalog: uiCatalog,
                inspectorViewModel: inspectorViewModel,
                playModeState: playModeState,
                trackedScenePlay: trackedScenePlay,
                playRuntime: playRuntime,
                onEntitySelected: onEntitySelected,
                onPlay: onPlay,
                onStop: onStop,
                onDocumentChanged: { [document] in workbench.applySceneViewportEdit($0, base: document) },
                onSceneInspectorRequested: onSceneInspectorRequested,
                annotationAgent: annotationAgent,
                onAnnotationAdded: onAnnotationAdded,
                onPreviewLoading: { [weak workbench, id = document.id] loading, owner in
                    workbench?.setPreviewLoading(loading, id: id, owner: owner)
                },
                isDocumentActive: isActive
            )
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .accessibilityIdentifier("AdaEditor.SceneEditor.ViewportPanel")
        }
        .overlay(anchor: .topLeading) {
            // Only the handle needs the exact width for its drag callback.
            GeometryReader { geometry in
                let width = EditorSceneHierarchyLayout.width(preferredHierarchyWidth, available: geometry.size.width)
                if !compact || width > 0 {
                    let overlap = compact ? (AdaEngineStyleLayoutSpec.dividerHitSize - AdaEngineStyleLayoutSpec.workspaceDividerSize) / 2 : 0
                    hierarchyDivider(availableWidth: geometry.size.width)
                        .offset(x: width - overlap)
                }
            }
        }
        .accessibilityIdentifier("AdaEditor.SceneEditor")
    }

    private func hierarchyDivider(availableWidth: Float) -> some View {
        EditorResizeHandle(
            axis: .horizontal,
            onResize: { translation in
                let start = hierarchyDragStart ?? EditorSceneHierarchyLayout.width(preferredHierarchyWidth, available: availableWidth)
                hierarchyDragStart = start
                preferredHierarchyWidth = EditorSceneHierarchyLayout.width(start + translation.width, available: availableWidth)
            },
            onResizeEnded: {
                hierarchyDragStart = nil
                UserDefaults.standard.set(preferredHierarchyWidth, forKey: "AdaEditor.SceneHierarchy.Width")
            #if os(Windows)
                // The native event loop does not flush Foundation preferences on exit.
                UserDefaults.standard.synchronize()
            #endif
            },
            usesReleasePosition: true,
            showsDivider: true
        )
        .accessibilityIdentifier("AdaEditor.SceneEditor.HierarchyResize")
    }

    private var openPrefab: (@MainActor (String) async throws -> Void)? {
        guard let projectRootURL else {
            return nil
        }
        return { entityID in
            try await workbench.openPrefabScene(
                documentID: document.id,
                entityID: entityID,
                projectRootURL: projectRootURL,
                resourceRootURL: resourceRootURL
            )
        }
    }

    private var sceneHierarchy: some View {
        EditorSceneHierarchySidebar(
            document: isActive ? document : nil,
            presentation: .embedded,
            groupShortcutMinimumWidth: compact ? 170 : 0,
            onSelectEntity: { entityID in
                if let annotationAgent, annotationAgent.sceneAnnotations.isSelecting,
                   let context = EditorAgentSceneContext(document: document, entityID: entityID) {
                    annotationAgent.sceneAnnotations.select(context)
                } else {
                    workbench.selectSceneEntity(documentID: document.id, entityID: entityID)
                    onEntitySelected?()
                }
            },
            onToggleEntityExpanded: { entityID in
                workbench.toggleSceneEntityExpanded(documentID: document.id, entityID: entityID)
            },
            onAddEntity: { parentID in
                workbench.presentEntityPicker(documentID: document.id, parentID: parentID)
            },
            onAddGroup: { parentID in
                workbench.addSceneGroup(documentID: document.id, parentID: parentID)
            },
            onSetEntityEnabled: { entityID, isEnabled in
                workbench.setSceneEntityEnabled(documentID: document.id, entityID: entityID, isEnabled: isEnabled)
            },
            onOpenPrefab: openPrefab,
            onSetEntityColor: { entityID, color in
                workbench.setSceneEntityColor(documentID: document.id, entityID: entityID, color: color)
            },
            onRenameEntity: { entityID, name in
                workbench.renameSceneEntity(documentID: document.id, entityID: entityID, name: name)
            },
            onDeleteEntity: { entityID in
                workbench.deleteSceneEntity(documentID: document.id, entityID: entityID)
            },
            onDuplicateEntity: { entityID in
                workbench.duplicateSceneEntity(documentID: document.id, entityID: entityID)
            },
            onCopyEntity: { entityID in
                workbench.copySceneEntity(documentID: document.id, entityID: entityID)
            },
            onPasteEntity: { parentID in
                workbench.pasteSceneEntity(documentID: document.id, parentID: parentID)
            },
            onReparentEntity: { entityID, parentID in
                workbench.reparentSceneEntity(documentID: document.id, entityID: entityID, parentID: parentID)
            },
            sceneDrop: compact ? annotationAgent?.sceneEntityDrop : nil,
            resolveDraggedEntity: { entityID in
                guard let current = workbench.sceneDocument(id: document.id) else {
                    return nil
                }
                return EditorAgentSceneContext(document: current, entityID: entityID)
            }
        )
    }
}

/// Resize the two retained panels without running either view builder.
private struct EditorScenePanelsLayout: Layout {
    let preferredWidth: Float
    let compact: Bool

    func sizeThatFits(_ proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> Size {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: Rect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        guard subviews.count == 2 else {
            return
        }
        let width = EditorSceneHierarchyLayout.width(preferredWidth, available: bounds.width)
        let gap = compact ? (width > 0 ? AdaEngineStyleLayoutSpec.workspaceDividerSize : 0) : AdaEngineStyleLayoutSpec.dividerHitSize
        var size = ProposedViewSize.zero
        size.height = bounds.height
        size.width = width
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: size)
        size.width = max(0, bounds.width - width - gap)
        subviews[1].place(at: Point(bounds.minX + width + gap, bounds.minY), anchor: .topLeading, proposal: size)
    }
}

enum EditorSceneHierarchyLayout {
    static func width(_ preferred: Float, available: Float) -> Float {
        let maximum = max(0, min(520, available - 248))
        return min(max(preferred, min(180, maximum)), maximum)
    }
}
