@_spi(AdaEngine) import AdaEngine

extension EditorInspectorSidebar {
    func colorField(fieldID: String, value: String, text: Binding<String>) -> some View {
        let colorValue = EditorInspectorColorValue(value)
        let mode = colorFieldModes[fieldID] ?? .rgba
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                colorPickerSwatch(fieldID: fieldID, value: colorValue, text: text)
                if mode == .rgba {
                    HStack(spacing: 4) {
                        ForEach(0..<4, id: \.self) { index in
                            colorChannelField(fieldID: fieldID, index: index, text: text)
                        }
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    editorTextField(text: colorTextBinding(fieldID: fieldID, mode: mode, value: colorValue, text: text))
                }
            }
            HStack(spacing: 4) {
                colorModeButton(.rgba, fieldID: fieldID, selectedMode: mode)
                colorModeButton(.hex, fieldID: fieldID, selectedMode: mode)
                Spacer()
            }
        }
        .frame(maxWidth: .infinity)
    }

    func colorPreview(from value: String) -> Color {
        let components =
            value
            .split { $0 == "," || $0 == " " || $0 == "\t" }
            .map { Float($0.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0 }
        return Color(
            red: components.indices.contains(0) ? components[0] : 0,
            green: components.indices.contains(1) ? components[1] : 0,
            blue: components.indices.contains(2) ? components[2] : 0,
            alpha: components.indices.contains(3) ? components[3] : 1
        )
    }

    @ViewBuilder
    func colorPickerSwatch(
        fieldID: String,
        value: EditorInspectorColorValue,
        text: Binding<String>
    ) -> some View {
        #if (canImport(AppKit) && os(macOS)) || (canImport(UIKit) && os(iOS)) || os(Windows)
            Button(action: {
                EditorPlatformColorPicker.present(value: value) { updatedValue in
                    clearColorDrafts(fieldID: fieldID)
                    text.wrappedValue = updatedValue.rgbaString
                }
            }) {
                RectangleShape()
                    .fill(colorPreview(from: value.rgbaString))
                    .frame(width: 30, height: 28)
                    .overlay { RoundedRectangleShape(cornerRadius: 5).stroke(theme.editorColors.border.opacity(0.92), lineWidth: 1) }
            }
            .buttonStyle(DefaultButtonStyle())
            .accessibilityIdentifier("AdaEditor.Inspector.ColorPicker.\(fieldID)")
        #else
            RectangleShape()
                .fill(colorPreview(from: value.rgbaString))
                .frame(width: 30, height: 28)
                .overlay { RoundedRectangleShape(cornerRadius: 5).stroke(theme.editorColors.border.opacity(0.92), lineWidth: 1) }
        #endif
    }

    private func colorChannelField(fieldID: String, index: Int, text: Binding<String>) -> some View {
        let label = ["R", "G", "B", "A"][index]
        return EditorNumericField.bound(
            label,
            text: colorChannelBinding(fieldID: fieldID, index: index, text: text),
            axis: label,
            rule: .init(minimum: 0, maximum: 1, clampsTypedValue: true),
            context: { viewModel.selectedEntity?.editorID ?? "" }
        )
        .accessibilityIdentifier("AdaEditor.Inspector.ColorChannel.\(fieldID).\(label)")
    }

    func colorChannelBinding(fieldID: String, index: Int, text: Binding<String>) -> Binding<String> {
        let draftID = "\(fieldID).rgba.\(index)"
        return Binding(
            get: {
                colorTextDrafts[draftID]
                    ?? EditorInspectorColorValue.format(EditorInspectorColorValue(text.wrappedValue).components[index])
            },
            set: { updatedText in
                guard let component = Float(updatedText), component.isFinite else {
                    return
                }
                colorTextDrafts[draftID] = nil
                let updated = EditorInspectorColorValue(text.wrappedValue).replacingComponent(at: index, with: component)
                text.wrappedValue = updated.rgbaString
            }
        )
    }

    private func clearColorDrafts(fieldID: String) {
        colorTextDrafts[fieldID] = nil
        for index in 0..<4 {
            colorTextDrafts["\(fieldID).rgba.\(index)"] = nil
        }
    }

    func colorTextBinding(
        fieldID: String,
        mode: ColorFieldMode,
        value: EditorInspectorColorValue,
        text: Binding<String>
    ) -> Binding<String> {
        Binding(
            get: {
                if let draft = colorTextDrafts[fieldID] {
                    return draft
                }
                return mode == .rgba ? value.rgbaString : value.hexString
            },
            set: { updatedText in
                colorTextDrafts[fieldID] = updatedText
                let updatedValue =
                    mode == .rgba
                    ? EditorInspectorColorValue(rgbaText: updatedText)
                    : EditorInspectorColorValue(hexText: updatedText)
                guard let updatedValue else {
                    return
                }
                text.wrappedValue = updatedValue.rgbaString
            }
        )
    }

    func colorModeButton(_ mode: ColorFieldMode, fieldID: String, selectedMode: ColorFieldMode) -> some View {
        Button(action: {
            colorFieldModes[fieldID] = mode
            clearColorDrafts(fieldID: fieldID)
        }) {
            Text(L10n.tr(mode.title))
                .font(.system(size: 9))
                .foregroundColor(mode == selectedMode ? theme.editorColors.text : theme.editorColors.muted)
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(
                    RoundedRectangleShape(cornerRadius: 4)
                        .fill(mode == selectedMode ? theme.editorColors.blue.opacity(0.22) : theme.editorColors.surface)
                )
        }
        .buttonStyle(DefaultButtonStyle())
        .accessibilityIdentifier("AdaEditor.Inspector.ColorMode.\(fieldID).\(mode.title)")
    }

    func assetReferenceField(fieldID: String, value: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Button(action: {
                activeAssetFieldID = activeAssetFieldID == fieldID ? nil : fieldID
                assetSearchText = ""
            }) {
                HStack(spacing: 7) {
                    Text("\u{E3F4}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 17))
                        .foregroundColor(theme.editorColors.purple)
                    Text(
                        value.isEmpty
                            ? (isSpineField(fieldID)
                                ? L10n.text("Choose skeleton...")
                                : isSpriteAnimationField(fieldID)
                                    ? L10n.text("Choose sprite animation…")
                                    : isParticleField(fieldID)
                                        ? L10n.text("Choose particle effect…")
                                        : isModelField(fieldID)
                                            ? L10n.text("Choose model…")
                                            : fieldID.hasSuffix(".map") ? L10n.text("Choose tile map…") : L10n.text("Choose texture…")) : value
                    )
                    .font(.system(size: 10))
                    .foregroundColor(value.isEmpty ? theme.editorColors.muted : theme.editorColors.text)
                    .lineLimit(1)
                    Spacer()
                    Text("\u{E8B6}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 15))
                        .foregroundColor(theme.editorColors.muted)
                }
                .padding(.horizontal, 8)
                .frame(height: 32)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.surface))
                .overlay { RoundedRectangleShape(cornerRadius: 5).stroke(theme.editorColors.border.opacity(0.92), lineWidth: 1) }
            }
            .buttonStyle(DefaultButtonStyle())
            .accessibilityIdentifier("AdaEditor.Inspector.AssetReference.\(fieldID)")
            .overlay {
                #if canImport(AppKit) && os(macOS)
                if !isModelField(fieldID) && !isSpineField(fieldID) {
                        EditorInspectorTextureDropTarget(
                            onClick: {
                                activeAssetFieldID = activeAssetFieldID == fieldID ? nil : fieldID
                                assetSearchText = ""
                            },
                            onDrop: { url in
                                let asset =
                                    isSpriteAnimationField(fieldID)
                                    ? viewModel.spriteAnimationAssets.first(where: { $0.absolutePath == url.path })
                                    : isParticleField(fieldID)
                                        ? viewModel.particleEffectAssets.first(where: { $0.absolutePath == url.path })
                                        : fieldID.hasSuffix(".map")
                                            ? viewModel.tileMapAssets.first(where: { $0.absolutePath == url.path })
                                            : viewModel.textureAsset(droppedFileURL: url)
                                guard let asset else {
                                    return
                                }
                                text.wrappedValue = asset.reference
                                activeAssetFieldID = nil
                            }
                        )
                }
                #endif
            }

            if activeAssetFieldID == fieldID {
                assetPicker(
                    text: text,
                    tileMaps: fieldID.hasSuffix(".map"),
                    models: isModelField(fieldID),
                    particles: isParticleField(fieldID),
                    spines: isSpineField(fieldID),
                    spriteAnimations: isSpriteAnimationField(fieldID)
                )
            }
        }
    }

    func sceneReferenceField(fieldID: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Button(action: {
                activeSceneFieldID = activeSceneFieldID == fieldID ? nil : fieldID
                viewModel.dismissComponentPicker()
                sceneSearchText = ""
            }) {
                HStack(spacing: 7) {
                    Text("\u{F720}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 17))
                        .foregroundColor(theme.editorColors.blue)
                    Text(verbatim: value.isEmpty ? L10n.tr("Choose scene prefab…") : value)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(value.isEmpty ? theme.editorColors.muted : theme.editorColors.text)
                        .lineLimit(1)
                    Spacer()
                    Text("\u{E8B6}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 15))
                        .foregroundColor(theme.editorColors.muted)
                }
                .padding(.horizontal, 8)
                .frame(height: 32)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.surface))
                .overlay { RoundedRectangleShape(cornerRadius: 5).stroke(theme.editorColors.border.opacity(0.92), lineWidth: 1) }
            }
            .buttonStyle(DefaultButtonStyle())
            .accessibilityIdentifier("AdaEditor.Inspector.SceneReference.\(fieldID)")
        }
    }

    @ViewBuilder
    var scenePickerPanel: some View {
        if let activeSceneFieldID,
            let field = viewModel.selectedEntity?.components
                .flatMap(\.fields)
                .first(where: { activeSceneFieldID == "\($0.typeName).\($0.field.key)" }) {
            scenePicker(text: viewModel.componentFieldBinding(typeName: field.typeName, field: field.field))
        }
    }

    func scenePicker(text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            TextField(L10n.text("Search project scenes"), text: Binding(get: { sceneSearchText }, set: { sceneSearchText = $0 }))
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(theme.editorColors.text)
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.background))
                .textFieldStyle(PlainTextFieldStyle())
                .accessibilityIdentifier("AdaEditor.Inspector.SceneSearch")
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    Button(action: {
                        text.wrappedValue = ""
                        activeSceneFieldID = nil
                    }) {
                        HStack(spacing: 6) {
                            Text("\u{E14C}")
                                .font(AdaEditorMaterialSymbolFont.font(size: 15))
                                .foregroundColor(theme.editorColors.muted)
                            Text(L10n.text("None"))
                                .font(.system(size: 10))
                                .foregroundColor(theme.editorColors.text)
                            Spacer()
                        }
                        .padding(.horizontal, 6)
                        .frame(height: 28)
                    }
                    .buttonStyle(DefaultButtonStyle())
                    if viewModel.sceneAssets(matching: sceneSearchText).isEmpty {
                        Text(L10n.text("No scene assets found in this project."))
                            .font(.system(size: 9))
                            .foregroundColor(theme.editorColors.muted)
                            .padding(6)
                    } else {
                        ForEach(viewModel.sceneAssets(matching: sceneSearchText), id: \.id) { scene in
                            Button(action: {
                                text.wrappedValue = scene.reference
                                activeSceneFieldID = nil
                            }) {
                                HStack(spacing: 6) {
                                    Text("\u{F720}")
                                        .font(AdaEditorMaterialSymbolFont.font(size: 15))
                                        .foregroundColor(theme.editorColors.blue)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(scene.name).font(.system(size: 10, weight: .bold)).foregroundColor(theme.editorColors.text)
                                        Text(scene.reference).font(.system(size: 9)).foregroundColor(theme.editorColors.muted).lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 6)
                                .frame(height: 32)
                            }
                            .buttonStyle(DefaultButtonStyle())
                            .accessibilityIdentifier("AdaEditor.Inspector.SceneAsset.\(scene.reference)")
                        }
                    }
                }
            }
            .frame(height: 126)
        }
        .padding(6)
        .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surfaceElevated))
        .overlay { RoundedRectangleShape(cornerRadius: 6).stroke(theme.editorColors.border.opacity(0.65), lineWidth: 1) }
    }

    private func isSpineField(_ fieldID: String) -> Bool {
        fieldID == "\(EditorBuiltInComponentType.spineSource).source"
    }

    private func isModelField(_ fieldID: String) -> Bool {
        fieldID == "\(EditorBuiltInComponentType.model3DSource).source"
    }

    private func isSpriteAnimationField(_ fieldID: String) -> Bool {
        fieldID == "\(EditorBuiltInComponentType.spriteAnimator).animations"
    }

    private func isParticleField(_ fieldID: String) -> Bool {
        fieldID == "\(EditorBuiltInComponentType.particleEmitter).effect"
    }

    func assetPicker(
        text: Binding<String>,
        tileMaps: Bool = false,
        models: Bool = false,
        particles: Bool = false,
        spines: Bool = false,
        spriteAnimations: Bool = false
    ) -> some View {
        let assets =
            spriteAnimations
            ? viewModel.spriteAnimationAssets(matching: assetSearchText)
            : spines
                ? viewModel.spineAssets.filter { assetSearchText.isEmpty || $0.reference.localizedCaseInsensitiveContains(assetSearchText) }
                : particles
                    ? viewModel.particleEffectAssets(matching: assetSearchText)
                    : models
                        ? viewModel.modelAssets(matching: assetSearchText)
                        : tileMaps ? viewModel.tileMapAssets(matching: assetSearchText) : viewModel.textureAssets(matching: assetSearchText)
        return VStack(alignment: .leading, spacing: 5) {
            TextField(
                spriteAnimations
                    ? L10n.text("Search sprite animations")
                    : spines
                        ? L10n.text("Search Spine skeletons")
                        : particles
                            ? L10n.text("Search particle effects")
                            : models
                                ? L10n.text("Search project models") : tileMaps ? L10n.text("Search project tile maps") : L10n.text("Search project textures"),
                text: Binding(get: { assetSearchText }, set: { assetSearchText = $0 })
            )
            .font(.system(size: 10, weight: .bold))
                .foregroundColor(theme.editorColors.text)
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.background))
                .textFieldStyle(PlainTextFieldStyle())
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    Button(action: {
                        text.wrappedValue = ""
                        activeAssetFieldID = nil
                    }) {
                        HStack(spacing: 6) {
                            Text("\u{E14C}")
                                .font(AdaEditorMaterialSymbolFont.font(size: 15))
                                .foregroundColor(theme.editorColors.muted)
                            Text(L10n.text("None"))
                                .font(.system(size: 10))
                                .foregroundColor(theme.editorColors.text)
                            Spacer()
                        }
                        .padding(.horizontal, 6)
                        .frame(height: 28)
                    }
                    .buttonStyle(DefaultButtonStyle())
                    if assets.isEmpty {
                        Text(
                            spriteAnimations
                                ? L10n.text("Create a Sprite Animation resource in Assets first.")
                                : spines
                                    ? L10n.text("Import a Spine skeleton and its atlas into Assets first.")
                                    : models
                                        ? L10n.text("Import a GLB or glTF into Assets first.")
                                        : tileMaps ? L10n.text("No tile maps found in this project.") : L10n.text("No image assets found in this project.")
                        )
                        .font(.system(size: 9))
                        .foregroundColor(theme.editorColors.muted)
                        .padding(6)
                    } else {
                        ForEach(assets, id: \.id) { asset in
                            Button(action: {
                                text.wrappedValue = asset.reference
                                activeAssetFieldID = nil
                            }) {
                                HStack(spacing: 6) {
                                    Text("\u{E3F4}")
                                        .font(AdaEditorMaterialSymbolFont.font(size: 15))
                                        .foregroundColor(theme.editorColors.purple)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(asset.name).font(.system(size: 10)).foregroundColor(theme.editorColors.text)
                                        Text(asset.reference).font(.system(size: 9)).foregroundColor(theme.editorColors.muted).lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 6)
                                .frame(height: 32)
                            }
                            .buttonStyle(DefaultButtonStyle())
                            .accessibilityIdentifier("AdaEditor.Inspector.AssetOption.\(asset.reference)")
                        }
                    }
                }
            }
            .frame(height: 126)
        }
        .padding(6)
        .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surfaceElevated))
        .overlay { RoundedRectangleShape(cornerRadius: 6).stroke(theme.editorColors.border.opacity(0.65), lineWidth: 1) }
    }
}
