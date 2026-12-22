import Foundation

/// The text form of control values and the colour conversion for linear light radiance.
enum EditorTweakValue {
    static func number(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 {
            return String(Int(value))
        }
        return String(Float(value))
    }

    /// "r, g, b, a" in sRGB.
    static func color(_ components: [Double]) -> String {
        components.map { number(($0 * 10_000).rounded() / 10_000) }.joined(separator: ", ")
    }

    static func components(_ value: String) -> [Double] {
        value.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
    }

    static func radiance(_ value: EditorSceneValue?) -> [Double] {
        guard case let .array(values)? = value, values.count == 3 else {
            return [1, 1, 1]
        }
        return values.map { $0.doubleValue ?? 1 }
    }

    static func displayColor(radiance: [Double]) -> [Double] {
        let scale = max(radiance.max() ?? 1, 1)
        return radiance.map { sRGB(linear: max($0, 0) / scale) } + [1]
    }

    /// The chosen hue in linear space. A radiance brighter than 1 keeps its peak.
    static func radiance(color: [Double], keeping current: [Double]) -> [Double] {
        let hue = color.prefix(3).map { linear(sRGB: min(max($0, 0), 1)) }
        let peak = current.max() ?? 1
        guard peak > 1, let chosen = hue.max(), chosen > 0 else {
            return hue
        }
        return hue.map { $0 * peak / chosen }
    }

    private static func linear(sRGB value: Double) -> Double {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    private static func sRGB(linear value: Double) -> Double {
        value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055
    }
}

/// Writes one control value into every target through the same field coding as the Inspector.
enum EditorTweakWriter {
    /// Number "2.5", toggle "true", choice raw value, colour "r, g, b, a" in sRGB. Returns the number of targets.
    @discardableResult
    static func apply(
        _ value: String,
        control: EditorTweakControl,
        to scene: inout EditorSceneModel,
        scripts: [EditorScriptableObjectDescriptor] = []
    ) throws -> Int {
        let binding = EditorTweakResolver.resolve(control, in: scene, scripts: scripts)
        if case let .broken(problem) = binding.state {
            throw problem
        }
        guard let field = binding.field else {
            throw EditorTweakProblem("Unknown field: \(control.field)")
        }
        let rejected = EditorTweakProblem("The field \(control.field) does not accept this value.")
        let text = try normalized(value, control: control, field: field, rejected: rejected)
        var updated = scene
        let radiance = control.kind == .color && EditorTweakResolver.isRadiance(binding.typeName, field.key)
        let components = control.kind == .color ? EditorTweakValue.components(text) : []
        if radiance, components.prefix(3).allSatisfy({ $0 <= 0 }), binding.targets.contains(where: { peak(of: $0, typeName: binding.typeName, in: scene) > 1 }) {
            throw EditorTweakProblem("A black colour would erase the brightness of the light. Lower its intensity instead.")
        }
        for target in binding.targets {
            var written = text
            if radiance {
                written = radianceText(text, of: target, typeName: binding.typeName, in: updated)
            } else if components.count == 3 {
                written = "\(text), \(EditorTweakValue.number(alpha(of: target, control: control, in: updated, scripts: scripts)))"
            }
            if binding.isScript {
                updated.updateScriptableObjectField(identifier: binding.typeName, field: field, value: written, in: target)
            } else {
                updated.updateField(typeName: binding.typeName, field: field, value: written, in: target)
            }
        }
        // A field rule may refuse a value without an error, so confirm that it was stored.
        if control.kind == .number, EditorTweakResolver.resolve(control, in: updated, scripts: scripts).state != .ready(text) {
            throw rejected
        }
        scene = updated
        return binding.targets.count
    }

    private static func normalized(
        _ value: String,
        control: EditorTweakControl,
        field: EditorComponentField,
        rejected: EditorTweakProblem
    ) throws -> String {
        switch control.kind {
        case .number:
            guard var number = Double(value), number.isFinite else { throw rejected }
            number = min(max(number, control.min ?? number), control.max ?? number)
            if field.kind == .int {
                number = number.rounded()
            }
            return EditorTweakValue.number(number)
        case .toggle:
            guard value == "true" || value == "false" else { throw rejected }
        case .color:
            let components = EditorTweakValue.components(value)
            // Three components keep the alpha of every target.
            guard components.count == 3 || components.count == 4, components.allSatisfy(\.isFinite) else { throw rejected }
        case .choice:
            guard control.options?.contains(where: { $0.value == value }) == true else { throw rejected }
        }
        return value
    }

    private static func alpha(
        of target: String,
        control: EditorTweakControl,
        in scene: EditorSceneModel,
        scripts: [EditorScriptableObjectDescriptor]
    ) -> Double {
        var single = control
        single.targets = .init(ids: [target])
        guard case let .ready(current) = EditorTweakResolver.resolve(single, in: scene, scripts: scripts).state else {
            return 1
        }
        let components = EditorTweakValue.components(current)
        return components.count == 4 ? components[3] : 1
    }

    private static func peak(of target: String, typeName: String, in scene: EditorSceneModel) -> Double {
        EditorTweakValue.radiance(scene.entities.first { $0.id == target }?.components[typeName]?["radiance"]).max() ?? 1
    }

    private static func radianceText(_ color: String, of target: String, typeName: String, in scene: EditorSceneModel) -> String {
        let current = EditorTweakValue.radiance(scene.entities.first { $0.id == target }?.components[typeName]?["radiance"])
        return EditorTweakValue.radiance(color: EditorTweakValue.components(color), keeping: current)
            .map { String($0) }
            .joined(separator: ", ")
    }
}
