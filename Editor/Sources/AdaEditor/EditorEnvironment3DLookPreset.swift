@_spi(AdaEngine) import AdaEngine

/// Studio side of ``PostProcessPreset3D``: applies a preset to an Environment 3D payload and reports which
/// preset the payload currently matches. Only preset-owned values are read or written; scenes store values,
/// never the preset name.
enum EditorEnvironment3DLookPreset {
    /// Key of the inspector-only row. It is not a payload field; writes with this key apply a preset.
    static let fieldKey = "lookPreset"
    /// Shown when the payload matches no preset. It cannot be selected.
    static let customValue = "custom"

    static let field = EditorComponentField(
        key: fieldKey,
        label: "Look Preset",
        kind: .enumeration(PostProcessPreset3D.allCases.map(\.rawValue))
    )

    static let labels: [String: String] = [
        PostProcessPreset3D.neutral.rawValue: "Neutral",
        PostProcessPreset3D.filmic.rawValue: "Filmic",
        customValue: "Custom",
    ]

    static let tooltip = "Applies a set of exposure, bloom and vignette values. You can edit them afterwards."

    private enum Value {
        case number(Float)
        case bool(Bool)
        case text(String)

        var sceneValue: EditorSceneValue {
            switch self {
            case let .number(value): .double(Double(value))
            case let .bool(value): .bool(value)
            case let .text(value): .string(value)
            }
        }

        func matches(_ stored: EditorSceneValue?) -> Bool {
            guard let stored else { return false }
            switch self {
            case let .number(value):
                guard let number = stored.doubleValue else { return false }
                return abs(number - Double(value)) < 1e-4
            case let .bool(value):
                return stored.boolValue == value
            case let .text(value):
                return stored.stringValue == value
            }
        }
    }

    /// Payload paths owned by presets, under `postProcess`, with their values in `settings`.
    private static func ownedValues(_ settings: PostProcess3D) -> [(path: [String], value: Value)] {
        let exposure = settings.autoExposure
        let bloom = settings.bloom
        let vignette = settings.vignette
        let entries: [([String], Value)] = [
            (["exposureEV"], .number(settings.exposureEV)),
            (["toneMapper"], .text(settings.toneMapper.rawValue)),
            (["autoExposure", "isEnabled"], .bool(exposure.isEnabled)),
            (["autoExposure", "minimumEV"], .number(exposure.minimumEV)),
            (["autoExposure", "maximumEV"], .number(exposure.maximumEV)),
            (["autoExposure", "speedUp"], .number(exposure.speedUp)),
            (["autoExposure", "speedDown"], .number(exposure.speedDown)),
            (["bloom", "isEnabled"], .bool(bloom.isEnabled)),
            (["bloom", "intensity"], .number(bloom.intensity)),
            (["bloom", "threshold"], .number(bloom.threshold)),
            (["bloom", "softKnee"], .number(bloom.softKnee)),
            (["bloom", "scatter"], .number(bloom.scatter)),
            (["vignette", "intensity"], .number(vignette.intensity)),
            (["vignette", "radius"], .number(vignette.radius)),
            (["vignette", "smoothness"], .number(vignette.smoothness)),
        ]
        return entries.map { entry in (path: ["postProcess"] + entry.0, value: entry.1) }
    }

    /// Writes the preset's owned values into `payload`, leaving every other value unchanged.
    static func apply(_ preset: PostProcessPreset3D, to payload: inout EditorComponentPayload) {
        var root = EditorSceneValue.object(payload)
        for entry in ownedValues(preset.settings) {
            root.setValue(entry.value.sceneValue, at: entry.path[...])
        }
        if case let .object(updated) = root {
            payload = updated
        }
    }

    /// The preset whose owned values all equal the payload's, or nil. A missing value counts as the engine default.
    static func matching(_ payload: EditorComponentPayload) -> PostProcessPreset3D? {
        let root = EditorSceneValue.object(payload)
        let defaults = Dictionary(uniqueKeysWithValues: ownedValues(PostProcess3D()).map { ($0.path, $0.value.sceneValue) })
        return PostProcessPreset3D.allCases.first { preset in
            ownedValues(preset.settings).allSatisfy { entry in
                entry.value.matches(root.value(at: entry.path[...]) ?? defaults[entry.path])
            }
        }
    }

    /// Value shown by the inspector row: a preset raw value or ``customValue``.
    static func displayedValue(_ payload: EditorComponentPayload) -> String {
        matching(payload)?.rawValue ?? customValue
    }

    /// Rebuilds the owned part of a payload from inspector field strings, so the row follows unsaved edits too.
    static func displayedValue(fields: [EditorInspectorSidebarViewModel.ComponentField]) -> String {
        var root = EditorSceneValue.object([:])
        for field in fields {
            let path = field.field.valuePath.isEmpty ? field.field.key.split(separator: ".").map(String.init) : field.field.valuePath
            root.setValue(.string(field.value), at: path[...])
        }
        guard case let .object(payload) = root else { return customValue }
        return displayedValue(payload)
    }
}

extension EditorInspectorSidebarViewModel {
    /// Shows the matching look preset and applies a chosen one as a single scene edit.
    func environmentLookPresetBinding() -> Binding<String> {
        let typeName = EditorBuiltInComponentType.environment3D
        let current = {
            let fields = self.selectedEntity?.components.first { $0.typeName == typeName }?.fields ?? []
            return EditorEnvironment3DLookPreset.displayedValue(fields: fields)
        }
        return Binding(
            get: current,
            set: { value in
                // Re-selecting the shown preset is not an edit and must not add a history entry.
                guard value != current(), PostProcessPreset3D(rawValue: value) != nil else { return }
                self.updateComponentField?(typeName, EditorEnvironment3DLookPreset.field, value)
            }
        )
    }
}

extension EditorInspectorSidebar {
    func environmentLookPresetRow(_ component: EditorInspectorSidebarViewModel.ComponentSection) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel(EditorEnvironment3DLookPreset.field.label)
            Text(verbatim: L10n.tr(EditorEnvironment3DLookPreset.tooltip))
                .font(.system(size: 10))
                .foregroundColor(theme.editorColors.muted)
                .lineLimit(3)
            EditorEnumField(
                cases: PostProcessPreset3D.allCases.map(\.rawValue),
                selection: viewModel.environmentLookPresetBinding(),
                accessibilityID: "AdaEditor.Inspector.Enum.\(component.typeName).\(EditorEnvironment3DLookPreset.fieldKey)",
                labels: EditorEnvironment3DLookPreset.labels
            )
        }
    }
}
