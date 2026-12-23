@_spi(AdaEngine) import AdaEngine
import Foundation

extension EditorSceneViewportView {
    func configureViewportModel() {
        let span = AdaTrace.startSpan("AdaEditor.SceneViewport.configureModel")
        defer { span.end() }
        let viewportModel = viewportModel
        let inspectorViewModel = inspectorViewModel
        let document = document
        let onDocumentChanged = onDocumentChanged
        let viewProxy = viewProxy
        let viewportPresentation = viewportPresentation
        viewportPresentation.annotationTheme = theme
        viewportPresentation.invalidateAnnotations()
        viewportModel.invalidatePreviewFrame()

        let loadResult = viewportModel.configure(
            sceneContent: document.content,
            model: document.sceneModel,
            sourceURL: document.absolutePath.map { URL(fileURLWithPath: $0) },
            resourceRootURL: resourceRootURL,
            scriptableObjectCatalog: inspectorViewModel.scriptableObjectCatalog,
            isHistoryChange: document.statusMessage == "Undo" || document.statusMessage == "Redo",
            replacesDocument: document.statusMessage == "Reloaded",
            onSelectionChanged: { [weak inspectorViewModel] selection in
                inspectorViewModel?.selectEntity(selection)
                if selection != nil {
                    onEntitySelected?()
                }
            },
            onDocumentContentChanged: { [weak viewportModel] content in
                guard viewportModel?.blocksEditing == false, let model = viewportModel?.sceneModel else {
                    return
                }
                var updatedDocument = document
                updatedDocument.content = content
                updatedDocument.sceneModel = model
                updatedDocument.isDirty = true
                updatedDocument.statusMessage = "Edited"
                updatedDocument.errorMessage = nil
                updatedDocument.loadSummary = EditorSceneLoadSummary(entityCount: model.entities.count, warnings: [])
                onDocumentChanged(updatedDocument)
            },
            onTransformChanged: { [weak inspectorViewModel] editorID, payload in
                inspectorViewModel?.updateLiveTransform(editorID: editorID, payload: payload)
            },
            onLocomotionInspectorChanged: { [weak inspectorViewModel, weak viewportModel] editorID, state in
                guard let viewportModel else {
                    return
                }
                inspectorViewModel?.updateLocomotionInspector(owner: viewportModel, editorID: editorID, state: state)
            }
        )
        if let loadResult, runtimeWarnings != loadResult.warnings {
            runtimeWarnings = loadResult.warnings
            viewProxy.redraw()
        }
        if sessionViewer != nil {
            return
        }
        if let agent = annotationAgent {
            let annotations = agent.sceneAnnotations
            viewportModel.setAnnotationMode(annotations.isSelecting)
            viewportModel.annotationEntityIDs = annotations.items.filter { $0.context.sceneRelativePath == document.relativePath }
                .map { $0.context.selectedEntityID }
            if let draft = annotations.draft, draft.context.sceneRelativePath == document.relativePath {
                viewportModel.annotationEntityIDs.append(draft.context.selectedEntityID)
            }
            viewportModel.onAnnotateEntity = { id in
                guard let context = EditorAgentSceneContext(document: document, entityID: id) else {
                    return
                }
                annotations.select(context)
                viewProxy.redraw()
            }
            viewportModel.onCancelAnnotation = { annotations.stopSelecting() }
        }
        inspectorViewModel.previewShaderValue = { [weak viewportModel, weak inspectorViewModel] type, name, value in
            guard viewportModel?.blocksEditing == false, let editorID = inspectorViewModel?.selectedEntity?.editorID,
                  let entityID = viewportModel?.entitiesByEditorID[editorID],
                  let entity = viewportModel?.world?.getEntityByID(entityID) else {
                return
            }
            // Preview in place. The slider binding records a single scene edit on release.
            if type == EditorBuiltInComponentType.sprite {
                try? entity.components[Sprite.self]?.canvasMaterial?.setValue([value], for: name)
            } else if type == EditorBuiltInComponentType.camera {
                try? entity.components[Camera.self]?.postEffect?.setValue([value], for: name)
            }
            viewProxy.redraw()
        }
        inspectorViewModel.setSceneViewportActions(
            owner: viewportModel,
            applyGizmoChange: { [weak viewportModel] gizmo in
                guard let viewportModel, !viewportModel.blocksEditing else {
                    return
                }
                viewportModel.updateSelectedGizmo(gizmo)
                viewportPresentation.refresh(viewportModel: viewportModel)
                viewProxy.redraw()
            },
            addEntity: { preset in
                Self.mutateSceneDocument(document: document, status: "Entity added", onDocumentChanged: onDocumentChanged) { model in
                    _ = model.addEntity(preset: preset)
                }
            },
            addComponent: { typeName in
                Self.mutateSceneDocument(document: document, status: "Component added", onDocumentChanged: onDocumentChanged) { model in
                    guard let selectedEntityID = model.editor?.selectedEntity else {
                        return
                    }
                    model.addComponent(typeName: typeName, to: selectedEntityID)
                }
            },
            removeComponent: { typeName in
                Self.mutateSceneDocument(document: document, status: "Component removed", onDocumentChanged: onDocumentChanged) { model in
                    guard let selectedEntityID = model.editor?.selectedEntity else {
                        return
                    }
                    model.removeComponent(typeName: typeName, from: selectedEntityID)
                }
            },
            updateComponentField: { [weak viewportModel] typeName, field, value in
                if typeName == EditorBuiltInComponentType.transform,
                    viewportModel?.applyMeshTerrainInspectorField(field, value: value) == true { return }
                Self.mutateSceneDocument(document: document, status: "Edited", onDocumentChanged: onDocumentChanged) { model in
                    guard let selectedEntityID = model.editor?.selectedEntity else {
                        return
                    }
                    model.updateField(typeName: typeName, field: field, value: value, in: selectedEntityID)
                }
            },
            addScriptableObject: { descriptor in
                Self.mutateSceneDocument(document: document, status: "Scriptable object added", onDocumentChanged: onDocumentChanged) { model in
                    guard let selectedEntityID = model.editor?.selectedEntity else {
                        return
                    }
                    model.addScriptableObject(descriptor, to: selectedEntityID)
                }
            },
            removeScriptableObject: { identifier in
                Self.mutateSceneDocument(document: document, status: "Scriptable object removed", onDocumentChanged: onDocumentChanged) { model in
                    guard let selectedEntityID = model.editor?.selectedEntity else {
                        return
                    }
                    model.removeScriptableObject(identifier: identifier, from: selectedEntityID)
                }
            },
            updateScriptableObjectField: { identifier, field, value in
                Self.mutateSceneDocument(document: document, status: "AdaScript field edited", onDocumentChanged: onDocumentChanged) { model in
                    guard let selectedEntityID = model.editor?.selectedEntity else {
                        return
                    }
                    model.updateScriptableObjectField(identifier: identifier, field: field, value: value, in: selectedEntityID)
                }
            }
        )
        inspectorViewModel.attachSceneViewport(
            decalViewport: showsDecalTool ? viewportModel : nil,
            numericViewport: document.isReadOnly ? nil : viewportModel,
            csgPreview: viewportModel.csgPreview,
            csgReadOnly: document.isReadOnly
        )
        inspectorViewModel.editCSG = { [weak viewportModel] edit in
            if case let .select(id) = edit {
                viewportModel?.onSelectEntity?(id)
                return
            }
            Self.mutateSceneDocument(document: document, status: "Edited", onDocumentChanged: onDocumentChanged) { model in
                switch edit {
                case .select:
                    break
                case let .addShape(shape, groupID):
                    let name = EditorCSGInspector.shapeLabels[shape.rawValue] ?? "CSG Box"
                    model.addCSGBox(to: groupID, name: L10n.tr(name), shape: shape)
                case let .moveBox(id, groupID, delta):
                    model.moveCSGBox(id, in: groupID, by: delta)
                case let .operation(operation, id):
                    model.setCSGOperation(operation, for: id)
                case let .texture(reference, groupID):
                    model.setCSGTexture(reference, in: groupID)
                case let .uvRepeats(repeats, groupID):
                    model.setCSGUVRepeats(repeats, in: groupID)
                }
            }
        }
        if !isAssetPreview {
            inspectorViewModel.setTerrainTools(
                owner: viewportModel,
                state: viewportModel.terrainEditing,
                create: { [weak viewportModel] in
                    guard let viewportModel, !viewportModel.blocksEditing else {
                        return
                    }
                    viewportModel.createTerrain()
                    viewportPresentation.refresh(viewportModel: viewportModel)
                    viewProxy.setNeedsDisplay()
                },
                detach: { [weak viewportModel] id in
                    guard let viewportModel, !viewportModel.blocksEditing, viewportModel.selectedEditorID == id else {
                        return
                    }
                    viewportModel.detachSelectedMeshTerrain()
                },
                settingsChanged: { [weak viewportModel] in
                    guard let viewportModel, !viewportModel.blocksEditing else {
                        return
                    }
                    viewportPresentation.refresh(viewportModel: viewportModel)
                    viewProxy.setNeedsDisplay()
                }
            )
        }
    }

    func preparePlayModeViewport() {
        viewportModel.disconnect()
        inspectorViewModel.clearSceneViewportActions(owner: viewportModel)
    }

    func redrawViewport() {
        viewportModel.invalidatePreviewFrame()
        // Annotations are captured for the next scene frame. Only changed ruler
        // or status values notify their layers; 3D rotation leaves the host intact.
        viewportPresentation.refresh(viewportModel: viewportModel)
        viewProxy.setNeedsDisplay()
    }

    func mutateSceneDocument(status: String, update: (inout EditorSceneModel) -> Void) {
        Self.mutateSceneDocument(document: document, status: status, onDocumentChanged: onDocumentChanged, update: update)
    }

    static func mutateSceneDocument(
        document: EditorSceneDocument,
        status: String,
        onDocumentChanged: (EditorSceneDocument) -> Void,
        update: (inout EditorSceneModel) -> Void
    ) {
        guard !document.isReadOnly, !document.isLoading, let previous = document.sceneModel ?? EditorSceneFileLoader.model(from: document.content) else {
            return
        }

        var model = previous
        update(&model)
        guard let content = try? model.encodedYAML(updatingEntitiesFrom: previous, in: document.content) else {
            return
        }

        var updatedDocument = document
        updatedDocument.sceneModel = model
        updatedDocument.content = content
        updatedDocument.isDirty = true
        updatedDocument.statusMessage = status
        updatedDocument.errorMessage = nil
        updatedDocument.loadSummary = EditorSceneLoadSummary(entityCount: model.entities.count, warnings: [])
        onDocumentChanged(updatedDocument)
    }
}
