@_spi(AdaEngine) import AdaEngine
import Foundation

extension EditorViewModel {
    static func shaderAssets(from items: [EditorProjectSidebarViewModel.Item]) -> [EditorInspectorSidebarViewModel.TextureAsset] {
        items.compactMap { item in
            guard !item.isFolder, ["gdshader", "wesl"].contains(URL(fileURLWithPath: item.title).pathExtension),
                  let root = item.assetRoot,
                  let reference = assetReference(
                    for: item.relativePath.replacingOccurrences(of: "\\", with: "/"),
                    assetsRoot: root.replacingOccurrences(of: "\\", with: "/")
                  ),
                  let source = absoluteFilePath(from: item.id) else { return nil }
            var assets = URL(fileURLWithPath: source)
            for _ in reference.dropFirst(7).split(separator: "/") { assets.deleteLastPathComponent() }
            for suffix in [".canvasmaterial", ".cameraeffect"] where FileManager.default.fileExists(atPath: source + suffix) {
                guard let data = try? EditorShaderPreview.read(reference + suffix, root: assets, preview: false) else { continue }
                if suffix == ".cameraeffect" {
                    guard (try? CameraPostEffect(data: data)) != nil else { continue }
                } else {
                    guard (try? ImportedCanvasMaterial(data: data)) != nil else { continue }
                }
                return .init(name: item.title, reference: reference + suffix, absolutePath: source + suffix)
            }
            return nil
        }
    }
}

extension EditorInspectorSidebar {
    func shaderFieldValue(_ key: String, type: String) -> String {
        viewModel.selectedEntity?.components.first { $0.typeName == type }?.fields.first { $0.field.key == key }?.value ?? ""
    }

    private func shaderConstraint(camera: Bool, type: String) -> String? {
        if camera {
            if shaderFieldValue("projection", type: type) == "perspective" || shaderFieldValue("pixelPerfect", type: type) == "true" {
                return L10n.text("Use an orthographic 2D camera and turn off Pixel Perfect to assign a post-effect.")
            }
        } else {
            if !shaderFieldValue("graphMaterialPath", type: type).isEmpty {
                return L10n.text("Clear Shader Graph before assigning a shader.")
            }
            if !["", "stretch"].contains(shaderFieldValue("imageMode", type: type)) {
                return L10n.text("Use Stretch image mode to assign a sprite shader.")
            }
        }
        return nil
    }

    func shaderReference(_ item: EditorInspectorSidebarViewModel.ComponentField, camera: Bool) -> some View {
        let binding = viewModel.componentFieldBinding(typeName: item.typeName, field: item.field)
        let identifier = item.typeName + ".shader"
        let suffix = camera ? ".cameraeffect" : ".canvasmaterial"
        let active = activeAssetFieldID == identifier
        let constraint = shaderConstraint(camera: camera, type: item.typeName)
        let source = String(item.value.dropLast(suffix.count))
        let assets = viewModel.shaderAssets.filter {
            $0.reference.hasSuffix(suffix) && (assetSearchText.isEmpty || $0.reference.localizedCaseInsensitiveContains(assetSearchText))
        }
        return VStack(alignment: .leading, spacing: 6) {
            if let constraint {
                Text(verbatim: constraint).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
            }
            Button(action: {
                activeAssetFieldID = active ? nil : identifier
                assetSearchText = ""
            }) {
                Text(verbatim: source.isEmpty ? L10n.text("Choose shader…") : source)
                    .font(.system(size: 11)).frame(maxWidth: .infinity, alignment: .leading)
            }
            .disabled(constraint != nil && source.isEmpty)
            .accessibilityIdentifier("AdaEditor.Inspector.Shader")
            if active {
                TextField(L10n.text("Search shaders"), text: Binding(get: { assetSearchText }, set: { assetSearchText = $0 }))
                    .font(.system(size: 11)).frame(height: 28)
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        Button(L10n.text("None")) { binding.wrappedValue = ""; activeAssetFieldID = nil }
                        if constraint == nil {
                            ForEach(assets) { asset in
                                Button(action: {
                                    binding.wrappedValue = asset.reference
                                    activeAssetFieldID = nil
                                }) {
                                    Text(verbatim: String(asset.reference.dropLast(suffix.count)))
                                        .font(.system(size: 11))
                                        .foregroundColor(asset.reference == item.value ? theme.editorColors.blue : theme.editorColors.text)
                                }
                            }
                            if assets.isEmpty {
                                Text(L10n.text("No matching shaders. Import a compatible source first."))
                                    .font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                            }
                        }
                    }
                }.frame(maxHeight: 180)
            }
            if !source.isEmpty {
                Button(L10n.text("Edit shader")) { viewModel.openShaderSource?(source) }
                    .accessibilityIdentifier("AdaEditor.Inspector.EditShader")
            }
        }
    }

    func shaderRange(_ item: EditorInspectorSidebarViewModel.ComponentField, bounds: [Float]) -> some View {
        let field = item.field
        let binding = viewModel.componentFieldBinding(typeName: item.typeName, field: field)
        let range = Double(bounds[0])...Double(bounds[1])
        let text = Binding<String>(
            get: { binding.wrappedValue },
            set: { input in
                guard let value = Double(input), range.contains(value), field.kind != .int || value.rounded() == value else {
                    return
                }
                binding.wrappedValue = input
            }
        )
        let number = Binding<Double>(
            get: { Double(text.wrappedValue) ?? range.lowerBound },
            set: { text.wrappedValue = field.kind == .int ? String(Int($0.rounded())) : String(Float($0)) }
        )
        return HStack(spacing: 6) {
            Slider(value: number, in: range, step: field.kind == .int ? 1 : 0) { value in
                viewModel.previewShaderValue?(item.typeName, field.label, Float(value))
            }
                .accessibilityIdentifier("AdaEditor.Inspector.ShaderRange.\(field.key)")
            EditorNumericField.bound(
                field.label,
                text: text,
                rule: .init(kind: field.kind == .int ? .integer : .decimal, minimum: range.lowerBound, maximum: range.upperBound),
                context: { viewModel.selectedEntity?.editorID ?? "" },
                preview: { input in
                    if let value = Float(input ?? text.wrappedValue) {
                        viewModel.previewShaderValue?(item.typeName, field.label, value)
                    }
                    return input
                }
            )
            .accessibilityIdentifier("AdaEditor.Inspector.Value.\(item.typeName).\(field.key)")
            .frame(width: 68)
        }
    }
}
