@_spi(AdaEngine) import AdaEngine
import Foundation
import Math

/// Shared by the desktop workspace and the embedded viewport.
struct EditorTerrainDockPanel: View {
    let state: EditorTerrainEditingState
    let onChange: () -> Void
    @Environment(\.theme) private var theme

    var viewport: EditorSceneViewportModel?
    var finish: (() -> Void)?
    @State private var settings: String?
    @State private var pinned = false
    private var mesh: Bool { viewport?.isMeshTerrainSource(for: viewport?.selectedEditorID) == true }
    private var legacy: Bool { viewport?.hasTerrainSelection == true && viewport?.terrainSourceEntity(for: viewport?.selectedEditorID) == nil }
    private var scattering: Bool { state.dockTab == "Mesh Instancing" }
    private var texturing: Bool { state.dockTab == "Materials" }
    private var layers: [TerrainLayerReference] { state.sourceManifest?.materials?.layers ?? [] }
    private var prototypes: [TerrainMeshPrototypeReference] { state.sourceManifest?.meshPrototypes ?? [] }
    private var titles: [String] {
        if legacy { return ["Sculpt"] }
        return ["Sculpt", "Materials", "Joining", "Mesh Instancing"] + (mesh ? [] : ["Height Generator"])
    }

    var body: some View {
        GeometryReader { area in
            let width = max(370, area.size.width - 24)
            let inline = scattering ? width >= 1830 : texturing && width >= 1440
            let compact = width < (scattering || texturing ? 970 : 820)
            ScrollView([.vertical, .horizontal]) {
                VStack(alignment: .leading, spacing: 5) {
                    if let viewport, !state.isEnabled {
                        targetPicker(viewport, compact: width < 510)
                        creationControls
                    } else {
                        toolbar(compact, width: width, inline: inline)
                        if (scattering || texturing) && !inline { brushBar(width) }
                        if viewport == nil { creationControls }
                        if scattering || texturing {
                            ZStack(anchor: .topTrailing) {
                                palette(width)
                                if settings == "Placement" { settingsPanel("Placement") }
                            }
                        } else {
                            HStack(alignment: .top, spacing: 14) {
                                if !legacy && viewport != nil { actionStrip.frame(width: 32) }
                                if state.dockTab == "Joining" {
                                    EditorMeshTerrainJoiningPanel(state: state, onChange: onChange)
                                } else if state.dockTab == "Height Generator" {
                                    generatorTools
                                } else {
                                    VStack { heading("Brush"); radius; strength }.frame(width: 290)
                                    sculptTools(area.size.width < 790)
                                }
                            }
                        }
                    }
                    if let message = state.sourceFailure ?? state.sourceStatus {
                        Text(L10n.tr(message)).foregroundColor(state.sourceFailure == nil ? theme.editorColors.muted : theme.editorColors.danger)
                    }
                }.padding(.horizontal, 12).padding(.vertical, 8)
            }
        }
        .foregroundColor(theme.editorColors.text)
        .background(theme.editorColors.surface)
        .frame(height: viewport == nil ? dockHeight : nil)
        .onChange(of: state.lastTarget) { _, _ in closeSettings() }
        .onChange(of: state.isEnabled) { _, _ in closeSettings() }
        .onChange(of: state.dockTab) { _, _ in closeSettings() }
        .accessibilityIdentifier("AdaEditor.Terrain.Dock")
    }

    @ViewBuilder private func targetPicker(_ viewport: EditorSceneViewportModel, compact: Bool) -> some View {
        let options = viewport.sceneModel?.entities.filter {
            $0.enabled && ($0.components[EditorBuiltInComponentType.terrain3DSource] != nil || $0.components[EditorTerrainPayload.typeName] != nil)
        } ?? []
        let preferred = options.first { $0.id == viewport.selectedEditorID } ?? options.first { $0.id == state.lastTarget } ?? options.first
        let label = Text(L10n.tr("Select a terrain"))
        let controls = HStack(spacing: 8) {
            if let preferred {
                EditorEnumField(cases: options.map(\.id), selection: Binding(get: { preferred.id }, set: { viewport.selectSpatialEntity($0) }),
                    labels: Dictionary(options.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first }), localizesValues: false).frame(width: 190)
                command("Edit Terrain") {
                    viewport.selectSpatialEntity(preferred.id)
                    if viewport.terrainSourceEntity(for: preferred.id) == nil || (mesh && state.dockTab == "Height Generator") { select("Sculpt") }
                    viewport.editSelectedTerrain()
                }
            }
        }
        if compact {
            VStack(alignment: .leading, spacing: 5) {
                label
                controls
            }
        } else {
            HStack(spacing: 8) {
                label
                controls
            }
        }
    }

    private func toolbar(_ compact: Bool, width: Float, inline: Bool) -> some View {
        HStack(spacing: 5) {
            if width >= 635, let name = viewport?.sceneModel?.entities.first(where: { $0.id == state.lastTarget })?.name {
                Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1).frame(maxWidth: 105)
            }
            if compact {
                EditorEnumField(cases: titles, selection: Binding(get: { state.dockTab }, set: select),
                    labels: ["Mesh Instancing": "Meshes"], compact: true).frame(width: width < 510 ? 120 : 148)
            } else {
                ForEach(titles, id: \.self) { title in
                    command(title == "Mesh Instancing" ? "Meshes" : title, active: state.dockTab == title) { select(title) }
                        .accessibilityIdentifier("AdaEditor.Terrain.Tab.\(title)")
                }
            }
            if inline {
                RectangleShape().fill(theme.editorColors.border).frame(width: 1, height: 24)
                brushBar(min(1000, width - 920))
            }
            Spacer(minLength: 4)
            if scattering {
                if width >= 510 { settingsButton("Placement") }
                command("Paint", active: state.sourceTool == .scatter) { setTool(.scatter) }.disabled(!state.usesBrush)
                command("Erase", active: state.sourceTool == .eraseMeshes) { setTool(.eraseMeshes) }.disabled(!state.usesBrush)
            } else if texturing {
                command("Paint", active: state.sourceTool == .paint) { setTool(.paint) }
                    .disabled(!layers.contains { $0.id == state.sourceLayerID } || state.isSourceBusy)
                    .accessibilityIdentifier("AdaEditor.Terrain.PaintMaterial")
                command("Erase", active: state.sourceTool == .erasePaint) { setTool(.erasePaint) }
                    .disabled(!layers.contains { $0.id == state.sourceLayerID } || state.isSourceBusy)
                    .accessibilityIdentifier("AdaEditor.Terrain.EraseMaterial")
            }
            if let finish { command("Done", action: finish) }
        }.frame(width: width, height: controlHeight)
    }

    private func select(_ title: String) {
        if let viewport, state.dockTab == "Joining", title != "Joining", let id = state.lastTarget {
            viewport.selectSpatialEntity(id)
        }
        closeSettings()
        state.dockTab = title
        setTool(title == "Mesh Instancing" ? .scatter : title == "Materials" ? .paint : .sculpt)
    }

    private func setTool(_ tool: EditorTerrainTool) {
        if state.sourceStroke != nil || state.stroke != nil || state.meshSculptPointerActive { state.sourceActions?.cancel?() }
        state.clearHover()
        state.sourceTool = tool
        onChange()
    }

    private func command(_ title: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if active { Text(verbatim: "\u{E5CA}").font(AdaEditorMaterialSymbolFont.font(size: 14)) }
                Text(L10n.tr(title)).font(.system(size: 12)).fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 8).frame(height: controlHeight)
            .background(theme.editorColors.blue.opacity(active ? 0.26 : 0))
        }.buttonStyle(EditorFieldButtonStyle(theme: theme))
    }

    private var creationControls: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(L10n.text("Terrain Type")).font(.system(size: 11))
                EditorEnumField(
                    cases: EditorTerrainCreationBackend.allCases.map(\.rawValue),
                    selection: Binding(
                    get: { state.creationBackend.rawValue },
                    set: { if let value = EditorTerrainCreationBackend(rawValue: $0) { state.creationBackend = value } }
                    ),
                    accessibilityID: "AdaEditor.Terrain.Backend"
                ).frame(width: 170)
                Button(action: { state.sourceActions?.create() }) {
                    Text(L10n.text("Create Terrain")).font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10).frame(height: controlHeight)
                }
                .buttonStyle(EditorFieldButtonStyle(theme: theme))
                .accessibilityIdentifier("AdaEditor.Terrain.Create")
            }
            .disabled(state.isSourceBusy)
        }
    }

    private var controlHeight: Float {
        #if IOS || VISIONOS || ANDROID
        44
        #else
        30
        #endif
    }

    private var dockHeight: Float {
        #if IOS || VISIONOS || ANDROID
        300
        #else
        274
        #endif
    }

    private func sculptTools(_ narrow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if narrow {
                HStack(spacing: 6) { mode(.raise); mode(.lower) }
                HStack(spacing: 6) { mode(.smooth); mode(.flatten) }
            } else {
                HStack(spacing: 6) { mode(.raise); mode(.lower); mode(.smooth); mode(.flatten) }
            }
            if !mesh && !legacy {
                Text(L10n.text("Brush Preset")).font(.system(size: 11))
                EditorEnumField(
                    cases: EditorTerrainBrushPreset.all.map(\.name),
                    selection: Binding(
                        get: { state.sourcePresetName.isEmpty ? "Soft hill" : state.sourcePresetName },
                        set: { name in
                            state.sourcePresetName = name
                            if let preset = EditorTerrainBrushPreset.all.first(where: { $0.name == name }) {
                                state.radius = preset.radius; state.strength = preset.strength
                            }
                            onChange()
                        }
                    ),
                    accessibilityID: "AdaEditor.Terrain.Preset"
                )
                Button(L10n.text("Add region")) { state.sourceActions?.extend() }.disabled(state.isSourceBusy)
                HStack {
                    command("Add solid", active: state.sourceTool == .add) { setTool(.add) }
                    command("Subtract solid", active: state.sourceTool == .subtract) { setTool(.subtract) }
                }
                EditorEnumField(cases: ["Sphere", "Box", "Capsule", "Palette mesh"], selection: Binding(get: { state.volumeOperand }, set: { state.volumeOperand = $0 }))
                    .frame(width: 145)
            }
        }.frame(width: narrow ? 316 : 420)
    }

}

extension EditorTerrainDockPanel {
    private func palette(_ width: Float) -> some View {
        let sidebar: Float = width >= 780 ? 114 : 0
        let available = width - sidebar - 42
        return HStack(alignment: .top, spacing: 0) {
            actionStrip.frame(width: 32)
            if sidebar > 0 {
                VStack(spacing: 5) {
                    command("Textures", active: texturing) { select("Materials") }
                        .accessibilityIdentifier("AdaEditor.Terrain.Palette.Textures")
                    command("Meshes", active: scattering) { select("Mesh Instancing") }
                        .accessibilityIdentifier("AdaEditor.Terrain.Palette.Meshes")
                }.frame(width: sidebar)
            }
            VStack(alignment: .leading, spacing: 6) {
                if texturing {
                    textureHeader(available)
                    textureCards.frame(width: available, height: 124, alignment: .topLeading)
                } else {
                    HStack {
                        if width > 800 { heading("Models") }
                        if viewport != nil { settingsButton("From Scene") }
                        if width < 510 { settingsButton("Placement") }
                        if width >= 950 { shortcuts(width: width, hasSidebar: true) }
                        Spacer()
                        if width < 510 {
                            EditorSceneToolbarButton(title: "Add Model…", symbol: "\u{E145}", identifier: "AdaEditor.Terrain.AddMesh", isEnabled: !state.isSourceBusy, size: controlHeight) {
                                state.sourceActions?.mesh()
                            }
                        } else {
                            command("Add Model…") { state.sourceActions?.mesh() }
                                .disabled(state.isSourceBusy).accessibilityIdentifier("AdaEditor.Terrain.AddMesh")
                        }
                    }
                    ZStack(anchor: .bottomLeading) {
                        modelCards.frame(width: available, height: 124, alignment: .topLeading)
                        if let settings, settings != "Placement" { settingsPanel(settings) }
                    }
                    if width < 950 { shortcuts(width: width, hasSidebar: sidebar > 0) }
                }
            }.frame(width: available)
            .onHover { inside in
                if !inside && !pinned { closeSettings() }
            }
        }.frame(width: width)
    }

    private func shortcuts(width: Float, hasSidebar: Bool) -> some View {
        HStack(spacing: 4) {
            if !hasSidebar && width >= 510 { command("Textures") { select("Materials") } }
            if !mesh {
                settingsButton("Scale")
                settingsButton("Rotation")
                settingsButton("Offset")
            }
            if width >= 660 { settingsButton("Density") }
        }
    }

    private var modelCards: some View {
        VStack(alignment: .leading, spacing: 5) {
            if prototypes.isEmpty {
                Text(L10n.tr("Add a GLB or VOX model to begin.")).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(prototypes, id: \.id) { item in
                            Button(action: { closeSettings(); state.sourcePrototypeID = item.id; onChange() }) {
                                EditorTerrainModelCard(path: item.assetPath, folder: state.sourceAssetFolder, selected: item.id == state.sourcePrototypeID)
                                    .id(state.sourceAssetFolder?.appendingPathComponent(item.assetPath))
                            }
                            .buttonStyle(EditorFieldButtonStyle(theme: theme))
                            .accessibilityIdentifier("AdaEditor.Terrain.Model.\(item.id)")
                            .accessibilityLabel(item.assetPath)
                        }
                    }
                }.frame(height: 96)
                ScrollView(.horizontal) {
                    Text(verbatim: prototypes.first { $0.id == state.sourcePrototypeID }?.assetPath ?? L10n.tr("Select a model"))
                        .font(.system(size: 11)).foregroundColor(theme.editorColors.muted).fixedSize(horizontal: true, vertical: false)
                }.frame(height: 22)
            }
        }
    }

    private var actionStrip: some View {
        VStack(spacing: 1) {
            ForEach(EditorTerrainBrushMode.allCases, id: \.self) { mode in
                EditorSceneToolbarButton(
                    title: mode.rawValue, symbol: symbol(mode), identifier: "AdaEditor.Terrain.Quick.\(mode.rawValue)",
                    isSelected: state.dockTab == "Sculpt" && state.sourceTool == .sculpt && state.mode == mode, size: 25
                ) {
                    state.mode = mode
                    state.sourcePresetName = ""
                    select("Sculpt")
                }
            }
            EditorSceneToolbarButton(title: "Materials", symbol: "\u{E3AE}", identifier: "AdaEditor.Terrain.Quick.Material", isSelected: state.dockTab == "Materials", size: 25) { select("Materials") }
            EditorSceneToolbarButton(title: "Meshes", symbol: "\u{E53B}", identifier: "AdaEditor.Terrain.Quick.Mesh", isSelected: scattering, size: 25) {
                select("Mesh Instancing")
            }
        }.background(theme.editorColors.surfaceElevated)
    }

    private func symbol(_ mode: EditorTerrainBrushMode) -> String {
        switch mode {
        case .raise: "\u{E5D8}"
        case .lower: "\u{E5DB}"
        case .smooth: "\u{E3B7}"
        case .flatten: "\u{E15B}"
        }
    }

    private func heading(_ title: String) -> some View {
        Text(L10n.tr(title)).font(.system(size: 12, weight: .semibold)).frame(height: controlHeight)
    }

    private var radius: some View {
        slider("Radius", value: Binding(get: { Double(state.radius) }, set: { state.radius = Float($0); onChange() }), range: 0.5...32, id: "Radius")
    }

    private var strength: some View {
        slider("Strength", value: Binding(get: { Double(state.strength) }, set: { state.strength = Float($0); onChange() }), range: 0.2...12, id: "Strength")
            .disabled(scattering)
    }

    private var density: some View {
        slider("Density", value: Binding(get: { state.meshDensity }, set: { state.meshDensity = $0 }), range: 0.01...12, id: "Density")
            .disabled(state.sourceTool == .eraseMeshes)
    }

    private var spacing: some View {
        slider("Spacing", value: Binding(get: { state.vegetationSpacing }, set: { state.vegetationSpacing = $0 }), range: 0.1...2, id: "Spacing")
            .disabled(mesh || state.sourceTool == .eraseMeshes)
    }

    @ViewBuilder private func brushBar(_ width: Float) -> some View {
        if texturing {
            let item = min(247, (width - 10) / 2)
            HStack(spacing: 10) {
                if width >= 590 { heading("Brush") }
                radius.frame(width: item)
                strength.frame(width: item)
            }
        } else if width < 870 {
            let item = (width - 10) / 2
            VStack(spacing: 2) {
                HStack(spacing: 10) { radius.frame(width: item); strength.frame(width: item) }
                HStack(spacing: 10) { density.frame(width: item); spacing.frame(width: item) }
            }
        } else {
            let item = min(247, (width - 84) / 4)
            HStack(spacing: 8) {
                heading("Brush")
                radius.frame(width: item)
                strength.frame(width: item)
                density.frame(width: item)
                spacing.frame(width: item)
            }
        }
    }

    private func closeSettings() {
        settings = nil
        pinned = false
    }

    private func settingsButton(_ title: String) -> some View {
        Button(action: {
            if settings == title && pinned { closeSettings() }
            else { settings = title; pinned = true }
        }) {
            HStack(spacing: 3) {
                Text(L10n.tr(title)).font(.system(size: 12)).fixedSize(horizontal: true, vertical: false)
                Text(verbatim: settings == title ? "\u{E5CE}" : "\u{E5CF}").font(AdaEditorMaterialSymbolFont.font(size: 16))
            }
            .padding(.horizontal, 6).frame(height: controlHeight)
            .background(theme.editorColors.blue.opacity(settings == title ? 0.26 : 0))
        }
        .buttonStyle(EditorFieldButtonStyle(theme: theme))
        .accessibilityIdentifier(title == "Density" ? "AdaEditor.Terrain.DensityMenu" : "AdaEditor.Terrain.\(title)")
        .onHover { inside in
            if inside && !pinned && title != "Placement" && title != "From Scene" {
                settings = title
            }
        }
    }

    private func settingsPanel(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                heading(title)
                Spacer()
                EditorSceneToolbarButton(title: "Close", symbol: "\u{E5CD}", identifier: "AdaEditor.Terrain.CloseSettings", size: 24) { closeSettings() }
            }
            if title == "From Scene", let viewport {
                TerrainScenePicker(viewport: viewport, close: closeSettings)
            }
            if title == "Rotation" {
                VStack(spacing: 3) {
                    slider("Fixed spin (°)", value: Binding(get: { state.fixedSpin }, set: { state.fixedSpin = $0 }), range: 0...360, id: "Spin")
                    slider("Random spin (°)", value: Binding(get: { state.randomSpin }, set: { state.randomSpin = $0 }), range: 0...360, id: "RandomSpin")
                    Toggle(L10n.text("Align to normal"), isOn: Binding(get: { state.alignToNormal }, set: { state.alignToNormal = $0 }))
                }.disabled(state.sourceTool == .eraseMeshes)
            }
            if title == "Offset" {
                slider("Height offset", value: Binding(get: { state.heightOffset }, set: { state.heightOffset = $0 }), range: -2...2, id: "OffsetY")
                    .disabled(state.sourceTool == .eraseMeshes)
            }
            if title == "Placement" || title == "Scale" {
                scaleFields
            }
            if title == "Placement" || title == "Density" {
                if title == "Density" {
                    slider("Density", value: Binding(get: { state.meshDensity }, set: { state.meshDensity = $0 }), range: 0.01...12, id: "PopupDensity")
                        .disabled(state.sourceTool == .eraseMeshes)
                }
                seed
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 4).frame(width: 300)
        .background(theme.editorColors.surfaceElevated)
        .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 4) }
    }

    private var scaleFields: some View {
        VStack(spacing: 3) {
            slider("Min scale", value: Binding(get: { state.vegetationScaleMin }, set: { state.vegetationScaleMin = $0 }),
                range: 0.1...state.vegetationScaleMax, id: "ScaleMin").disabled(mesh || state.sourceTool == .eraseMeshes)
            slider("Max scale", value: Binding(get: { state.vegetationScaleMax }, set: { state.vegetationScaleMax = $0 }),
                range: state.vegetationScaleMin...3, id: "ScaleMax").disabled(mesh || state.sourceTool == .eraseMeshes)
            slider("Max slope", value: Binding(get: { state.vegetationSlope }, set: { state.vegetationSlope = $0 }), range: 0...90, id: "Slope")
                .disabled(mesh || state.sourceTool == .eraseMeshes)
        }
    }

    private var seed: some View {
        HStack {
            Text(L10n.text("Seed: \(state.noise.seed)")).font(.system(size: 12))
            Spacer()
            command("New Seed") { state.noise.seed &+= 1 }
        }.disabled(state.sourceTool == .eraseMeshes)
    }

    private var generatorTools: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                slider("Height Amplitude", value: Binding(get: { Double(state.noise.amplitude) }, set: { state.noise.amplitude = Float($0) }), range: 0...40, id: "NoiseAmplitude")
                slider("Noise Frequency", value: Binding(get: { Double(state.noise.frequency) }, set: { state.noise.frequency = Float($0) }), range: 0.005...0.15, id: "NoiseFrequency")
            }.frame(width: 250)
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.text("Five noise octaves generate hills and valleys."))
                    .font(.system(size: 11))
                Text(L10n.text("Seed: \(state.noise.seed)")).font(.system(size: 12)).font(.system(size: 11))
                Button(L10n.text("New Seed")) { state.noise.seed &+= 1 }
                Button(L10n.text("Generate Heightmap")) { state.sourceActions?.generate() }
                    .disabled(state.isSourceBusy).accessibilityIdentifier("AdaEditor.Terrain.Generate")
            }.frame(width: 300)
        }
    }

    private func mode(_ mode: EditorTerrainBrushMode) -> some View {
        command(mode.rawValue, active: state.mode == mode && state.sourceTool == .sculpt) {
            state.mode = mode
            state.sourcePresetName = ""
            setTool(.sculpt)
        }.accessibilityIdentifier("AdaEditor.Terrain.Mode.\(mode.rawValue)")
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, id: String) -> some View {
        HStack(spacing: 6) {
            Text(L10n.tr(title)).font(.system(size: 11)).lineLimit(1).frame(width: ["Radius", "Strength", "Density", "Spacing"].contains(id) ? 61 : 100, alignment: .leading)
            EditorTweakSlider(value: value.wrappedValue, range: range, step: nil,
                onChange: { value.wrappedValue = $0 }, onEnd: { value.wrappedValue = $0 }, onCancel: {})
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 24)
                .accessibilityLabel(L10n.tr(title))
            EditorNumericField.bound(title, text: Binding(get: { String(value.wrappedValue) }, set: { if let number = Double($0) { value.wrappedValue = number } }),
                rule: .init(minimum: range.lowerBound, maximum: range.upperBound), height: 26).frame(width: 58)
        }.frame(height: 28).accessibilityIdentifier("AdaEditor.Terrain.\(id)")
    }
}

private struct TerrainScenePicker: View {
    let viewport: EditorSceneViewportModel
    let close: () -> Void
    @Environment(\.theme) private var theme
    @State private var selectedID: String?
    @State private var level: Int?

    var body: some View {
        let options = viewport.sceneModel?.entities.compactMap(TerrainSceneModel.init) ?? []
        if let model = options.first(where: { $0.id == selectedID }) ?? (selectedID == nil ? options.first : nil) {
            let indices = model.levels.keys.sorted()
            let chosen = level ?? indices.first ?? 0
            VStack(alignment: .leading, spacing: 2) {
                EditorEnumField(
                    cases: options.map(\.id),
                    selection: Binding(get: { model.id }, set: { selectedID = $0; level = nil }),
                    accessibilityID: "AdaEditor.Terrain.SceneModels",
                    labels: Dictionary(options.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first }),
                    localizesValues: false, compact: true
                )
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(indices, id: \.self) { index in
                            Button(action: { selectedID = model.id; level = index }) {
                                HStack(spacing: 3) {
                                    if chosen == index { Text(verbatim: "\u{E5CA}").font(AdaEditorMaterialSymbolFont.font(size: 14)) }
                                    Text(verbatim: "LOD \(index)").font(.system(size: 12))
                                }
                                .padding(.horizontal, 6).frame(height: 26)
                                .background(theme.editorColors.blue.opacity(chosen == index ? 0.26 : 0))
                            }
                            .buttonStyle(EditorFieldButtonStyle(theme: theme))
                            .accessibilityIdentifier("AdaEditor.Terrain.LOD.\(index)")
                        }
                    }
                }.frame(height: 30)
                if let path = model.levels[chosen] {
                    ScrollView(.horizontal) {
                        Text(verbatim: path).font(.system(size: 11)).fixedSize(horizontal: true, vertical: false)
                            .accessibilityLabel(path).accessibilityIdentifier("AdaEditor.Terrain.ScenePath")
                    }.frame(height: 19)
                    Button(action: {
                        if viewport.addTerrainModel(model, level: chosen) { close() }
                    }) {
                        Text(L10n.tr("Add to palette")).font(.system(size: 12)).padding(.horizontal, 8).frame(height: 28)
                    }.buttonStyle(EditorFieldButtonStyle(theme: theme)).disabled(viewport.terrainEditing.isSourceBusy)
                    .accessibilityIdentifier("AdaEditor.Terrain.AddFromScene")
                }
            }
            .onAppear { if selectedID == nil { selectedID = model.id } }
        } else if let first = options.first {
            Button(action: { selectedID = first.id; level = nil }) {
                Text(L10n.tr("Select a model")).padding(6)
            }.buttonStyle(EditorFieldButtonStyle(theme: theme))
        } else {
            Text(L10n.tr("Select a scene with a GLB or VOX model.")).font(.system(size: 12))
        }
    }
}

extension EditorTerrainDockPanel {
    private func textureHeader(_ available: Float) -> some View {
        HStack(spacing: 6) {
            if available >= 600 { heading("Layers") }
            command("Auto layers") { state.sourceActions?.materials() }
                .editorCommandHelp("Automatic Grass / Rock / Snow", shortcut: nil, offset: controlHeight + 6, isEnabled: true, identifier: "AdaEditor.Terrain.AutoHelp")
                .accessibilityIdentifier("AdaEditor.Terrain.AutoLayers")
            Toggle(L10n.text("Variation"), isOn: Binding(
                get: { state.usesTextureVariation },
                set: { state.usesTextureVariation = $0; state.sourceActions?.variation() }
            ))
            .font(.system(size: 12))
            .toggleStyle(SwitchToggleStyle(
                tint: theme.editorColors.blue, offTint: theme.editorColors.border, labelColor: theme.editorColors.text,
                rowBorder: theme.editorColors.border, minimumLabelControlSpacing: 6, rowCornerRadius: 4, rowHeight: controlHeight, horizontalPadding: 8
            ))
            .frame(width: 152, height: controlHeight)
            .disabled(layers.isEmpty)
            .accessibilityLabel(L10n.tr("Reduce texture repetition"))
            .accessibilityIdentifier("AdaEditor.Terrain.Variation")
            Spacer()
            if available < 440 {
                EditorSceneToolbarButton(title: "Add Texture…", symbol: "\u{E145}", identifier: "AdaEditor.Terrain.AddMaterial", size: controlHeight) {
                    state.sourceActions?.texture()
                }
            } else {
                command("Add Texture…") { state.sourceActions?.texture() }
                    .accessibilityIdentifier("AdaEditor.Terrain.AddMaterial")
            }
        }.frame(height: controlHeight).disabled(state.isSourceBusy || state.sourceManifest == nil)
    }

    private var textureCards: some View {
        VStack(alignment: .leading, spacing: 5) {
            if layers.isEmpty {
                Text(L10n.tr("Add a PNG or JPEG texture, or create automatic layers."))
                    .font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                    .accessibilityIdentifier("AdaEditor.Terrain.EmptyMaterials")
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(layers, id: \.id) { layer in
                            Button(action: {
                                state.sourceLayerID = layer.id
                                setTool(.paint)
                            }) {
                                EditorTerrainMaterialCard(layer: layer, folder: state.sourceAssetFolder, selected: state.sourceLayerID == layer.id)
                                    .id(state.sourceAssetFolder?.appendingPathComponent(layer.albedoPath ?? ""))
                            }
                            .buttonStyle(EditorFieldButtonStyle(theme: theme))
                            .accessibilityIdentifier("AdaEditor.Terrain.Material.\(layer.id)")
                            .accessibilityLabel(layer.name)
                        }
                    }
                }.frame(height: 96)
                if let layer = layers.first(where: { $0.id == state.sourceLayerID }) {
                    ScrollView(.horizontal) {
                        Text(verbatim: layer.albedoPath ?? layer.name).font(.system(size: 11))
                            .foregroundColor(theme.editorColors.muted).fixedSize(horizontal: true, vertical: false)
                    }.frame(height: 22)
                }
            }
        }
    }
}

private struct EditorTerrainMaterialCard: View {
    let layer: TerrainLayerReference
    let folder: URL?
    let selected: Bool
    @State private var preview: Image?
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 2) {
            ZStack(anchor: .topTrailing) {
                Color(red: layer.tint.x, green: layer.tint.y, blue: layer.tint.z).frame(width: 64, height: 64)
                if let preview { preview.resizable().frame(width: 64, height: 64) }
                if selected {
                    Text(verbatim: "\u{E86C}").font(AdaEditorMaterialSymbolFont.font(size: 17)).foregroundColor(theme.editorColors.controlInfo)
                        .background(theme.editorColors.surfaceElevated)
                }
            }
            Text(verbatim: layer.name).font(.system(size: 10)).lineLimit(1).frame(width: 74)
        }
        .frame(width: 80, height: 90)
        .background(theme.editorColors.blue.opacity(selected ? 0.19 : 0))
        .overlay {
            RoundedRectangleShape(cornerRadius: 4).stroke(selected ? theme.editorColors.controlInfo : theme.editorColors.border, lineWidth: 1)
        }
        .task { await loadPreview() }
    }

    private func loadPreview() {
        if let folder, let path = layer.albedoPath {
            preview = try? Image(contentsOf: folder.appendingPathComponent(path))
        }
    }
}

struct EditorTerrainModelCard: View {
    let path: String
    let folder: URL?
    let selected: Bool
    @Environment(\.theme) private var theme
    @State private var image: Image?

    private var label: String {
        let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        return name.count > 10 ? String(name.prefix(5)) + "…" + String(name.suffix(4)) : name
    }

    var body: some View {
        VStack(spacing: 2) {
            ZStack(anchor: .topTrailing) {
                if let image {
                    image.resizable().frame(width: 64, height: 64)
                } else {
                    Text(verbatim: "\u{E8F1}").font(AdaEditorMaterialSymbolFont.font(size: 28))
                        .foregroundColor(theme.editorColors.muted).frame(width: 64, height: 64)
                }
                if selected {
                    Text(verbatim: "\u{E86C}").font(AdaEditorMaterialSymbolFont.font(size: 17)).foregroundColor(theme.editorColors.controlInfo)
                }
            }
            Text(verbatim: label)
                .font(.system(size: 10)).lineLimit(1).frame(width: 74)
        }
        .frame(width: 80, height: 90)
        .background(theme.editorColors.blue.opacity(selected ? 0.19 : 0))
        .overlay {
            RoundedRectangleShape(cornerRadius: 4).stroke(selected ? theme.editorColors.controlInfo : theme.editorColors.border, lineWidth: 1)
        }
        .task {
            guard let folder, let data = await TerrainModelPreview.load(folder, path), !Task.isCancelled else { return }
            await MainActor.run { image = Image(width: 96, height: 96, data: data) }
        }
    }
}

/// A bounded CPU thumbnail. Never creates a preview world, GPU mesh or remote resource.
private enum TerrainModelPreview {
    @concurrent
    static func load(_ folder: URL, _ path: String) async -> Data? {
        let root = folder.standardizedFileURL.resolvingSymlinksInPath()
        let url = root.appendingPathComponent(path).standardizedFileURL
        guard url.pathExtension.lowercased() == "glb", !Task.isCancelled,
              let model = try? await NativeGLTFLoader(resourceRoot: root, maximumTotalBytes: 16_777_216).load(url: url),
              let primitives = model.meshes.first?.primitives else { return nil }
        var pixels = [UInt8](repeating: 0, count: 96 * 96 * 4)
        var depth = [Float](repeating: -.infinity, count: 96 * 96)
        var budget = 1_000_000
        let triangles = primitives.filter { $0.mode == .triangles }
        var vertices: [[Vector3]] = []
        var remaining = 200_000
        for primitive in triangles {
            guard !Task.isCancelled, let source = primitive.attributes[.position], source.count <= remaining else { return nil }
            remaining -= source.count
            let points = source.vector3Values().map { p in
                Vector3(0.94 * p.x - 0.34 * p.z, -p.y + 0.13 * p.x + 0.36 * p.z, 0.34 * p.x + 0.38 * p.y + 0.94 * p.z)
            }
            guard !points.isEmpty, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else { return nil }
            vertices.append(points)
        }
        // Keep the relative sizes and offsets of material groups in a single mesh.
        let xs = vertices.joined().map(\.x), ys = vertices.joined().map(\.y)
        let left = xs.min() ?? 0, top = ys.min() ?? 0
        let width = (xs.max() ?? 0) - left, height = (ys.max() ?? 0) - top
        guard width.isFinite, height.isFinite else { return nil }
        let scale = 90 / max(0.00001, width, height)
        for (primitive, points) in zip(triangles, vertices) {
            guard budget > 0, !Task.isCancelled else { break }
            let screen = points.map { Vector3(48 + ($0.x - left - width / 2) * scale, 48 + ($0.y - top - height / 2) * scale, $0.z * scale) }
            let indices = primitive.indices ?? points.indices.map(UInt32.init)
            let color = primitive.materialIndex.flatMap { model.materials.indices.contains($0) ? model.materials[$0].baseColorFactor : nil } ?? .one
            for i in stride(from: 0, to: indices.count - 2, by: 3) {
                let a = Int(indices[i]), b = Int(indices[i + 1]), c = Int(indices[i + 2])
                guard screen.indices.contains(a), screen.indices.contains(b), screen.indices.contains(c) else { continue }
                rasterize(screen[a], screen[b], screen[c], color, &pixels, &depth, &budget)
                if budget <= 0 || Task.isCancelled { break }
            }
        }
        return depth.contains(where: { $0.isFinite }) ? Data(pixels) : nil
    }

    private static func rasterize(_ a: Vector3, _ b: Vector3, _ c: Vector3, _ tint: Vector4, _ pixels: inout [UInt8], _ depth: inout [Float], _ budget: inout Int) {
        let u = b - a, v = c - a
        let det = u.x * v.y - u.y * v.x
        guard abs(det) > 0.00001 else { return }
        let dx = (u.z * v.y - u.y * v.z) / det, dy = (u.x * v.z - u.z * v.x) / det
        let light = 0.43 + 0.68 * max(0, (0.62 + 0.36 * dx + 0.71 * dy) / (1 + dx * dx + dy * dy).squareRoot())
        func channel(_ value: Float) -> UInt8 {
            value.isFinite ? UInt8(255 * min(1, max(0, value).squareRoot() * light)) : 0
        }
        guard light.isFinite else { return }
        let red = channel(tint.x), green = channel(tint.y), blue = channel(tint.z)
        for y in Int(min(a.y, b.y, c.y))...Int(max(a.y, b.y, c.y)) where (0..<96).contains(y) {
            for x in Int(min(a.x, b.x, c.x))...Int(max(a.x, b.x, c.x)) where (0..<96).contains(x) {
                budget -= 1
                let px = Float(x) + 0.5 - a.x, py = Float(y) + 0.5 - a.y
                let s = (px * v.y - py * v.x) / det, t = (py * u.x - px * u.y) / det
                let index = y * 96 + x, z = a.z + s * u.z + t * v.z
                guard s >= 0, t >= 0, s + t <= 1, z > depth[index] else { continue }
                depth[index] = z
                pixels[index * 4] = red
                pixels[index * 4 + 1] = green
                pixels[index * 4 + 2] = blue
                pixels[index * 4 + 3] = 255
            }
        }
    }
}
