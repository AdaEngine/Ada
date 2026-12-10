@_spi(AdaEngine) import AdaEngine
import Foundation

extension EditorComponentRegistry {
    /// The dropdown value that leaves `contributesLight` out of the payload, so that it follows `isOccluder`.
    static let followsOccluderValue = "followsOccluder"

    /// Shows the values the engine uses: `isOccluder` defaults to true, and `contributesLight` follows it until set.
    static let globalIlluminationOccluder3DDescriptor = EditorComponentDescriptor(
        typeName: EditorBuiltInComponentType.globalIlluminationOccluder3D,
        displayName: "Global Illumination Occluder 3D",
        category: "3D",
        description: "Sets whether the entity and its children block light and light their neighbours in dynamic global illumination.",
        requiredComponentTypeNames: [],
        fields: [occluderField, contributesLightField],
        makeDefaultPayload: { ["isOccluder": .bool(true)] },
        decode: { payload in
            try JSONDecoder().decode(GlobalIlluminationOccluder3D.self, from: JSONEncoder().encode(payload))
        }
    )

    private static let occluderField: EditorComponentField = {
        var field = EditorComponentField(key: "isOccluder", label: "Occluder", kind: .bool)
        field.defaultValue = .bool(true)
        return field
    }()

    private static let contributesLightField: EditorComponentField = {
        var field = EditorComponentField(
            key: "contributesLight",
            label: "Contributes light",
            kind: .enumeration([followsOccluderValue, "true", "false"])
        )
        field.coding = .optionalBool
        field.enumerationLabels = [followsOccluderValue: "Same as occluder", "true": "Yes", "false": "No"]
        return field
    }()

    /// Names the value "Same as occluder" currently gives, from the `isOccluder` value of the same payload.
    static func occluderFieldForInspector(_ field: EditorComponentField, in payload: EditorComponentPayload) -> EditorComponentField {
        guard field.key == contributesLightField.key else {
            return field
        }
        let isOccluder = payload[occluderField.key]?.boolValue ?? true
        var shown = field
        shown.enumerationLabels[followsOccluderValue] = isOccluder ? "Same as occluder (Yes)" : "Same as occluder (No)"
        return shown
    }
}
