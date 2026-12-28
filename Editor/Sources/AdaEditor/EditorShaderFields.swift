@_spi(AdaEngine) import AdaEngine
import Foundation

/// Only viewport loads opt in. Game and export loads always read the committed file.
enum EditorShaderPreview {
    @TaskLocal static var active: [URL: Data] = [:]

    static func url(_ reference: String, root: URL) -> URL? {
        guard reference.hasPrefix("@res://"), !reference.contains("\\") else {
            return nil
        }
        let base = root.standardizedFileURL.resolvingSymlinksInPath()
        let relative = String(reference.dropFirst(7))
        guard !relative.contains(":"), !relative.split(separator: "/").contains("..") else {
            return nil
        }
        let file = base.appendingPathComponent(relative).standardizedFileURL.resolvingSymlinksInPath()
        guard file.pathComponents.starts(with: base.pathComponents), file.pathComponents.count > base.pathComponents.count else {
            return nil
        }
        return file
    }

    static func read(_ reference: String, root: URL?, preview: Bool) throws -> Data {
        guard let root, let file = url(reference, root: root) else { throw CanvasError.invalidArtifact }
        if preview, let data = active[file] {
            return data
        }
        let limits = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard limits.isRegularFile == true, let size = limits.fileSize, size <= 8 * 1_024 * 1_024 else {
            throw CanvasError.invalidArtifact
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: size + 1), data.count == size else {
            throw CanvasError.invalidArtifact
        }
        return data
    }
}

enum EditorShaderFields {
    enum Role: Equatable, Sendable {
        case path(camera: Bool)
        case parameter(String, [Float], Int)
        case reset
    }

    static func path(camera: Bool) -> EditorComponentField {
        var field = EditorComponentField(key: "shaderPath", label: camera ? "Post-effect" : "Material", kind: .assetReference)
        field.shaderRole = .path(camera: camera)
        field.valuePath = ["shader", "path"]
        return field
    }

    static var reset: EditorComponentField {
        var field = EditorComponentField(key: "resetShader", label: "Shader parameters", kind: .string)
        field.shaderRole = .reset
        return field
    }

    static func parameter(_ uniform: CanvasProgram.Uniform) -> EditorComponentField {
        let kind: EditorComponentFieldKind
        switch uniform.kind {
        case "bool": kind = .bool
        case "int" where !uniform.labels.isEmpty: kind = .enumeration(uniform.labels.indices.map { String($0) })
        case "int": kind = .int
        case "vec2": kind = .vector2
        case "vec3": kind = .vector3
        case "vec4": kind = uniform.hint == "source_color" ? .color : .vector4
        default: kind = .float
        }
        var field = EditorComponentField(key: "shaderValue:" + uniform.name, label: uniform.name, kind: kind)
        field.shaderRole = .parameter(uniform.kind, uniform.bounds, uniform.values.count)
        field.enumerationLabels = Dictionary(uniqueKeysWithValues: uniform.labels.enumerated().map { (String($0.offset), $0.element) })
        field.valuePath = ["shader", "values", uniform.name, "value"]
        field.defaultValue = array(uniform.values)
        return field
    }

    private static func array(_ values: [Float]) -> EditorSceneValue {
        .array(values.map { Int(exactly: $0).map(EditorSceneValue.int) ?? .double(Double($0)) })
    }

    static func reference(_ payload: EditorComponentPayload) -> String? {
        guard case let .object(shader)? = payload["shader"], case let .string(path)? = shader["path"] else {
            return nil
        }
        return path
    }

    static func display(_ field: EditorComponentField, in payload: EditorComponentPayload) -> String {
        guard case let .parameter(kind, _, _) = field.shaderRole else {
            return reference(payload) ?? ""
        }
        var value = field.defaultValue
        if case let .object(item)? = EditorSceneValue.object(payload).value(at: field.valuePath.dropLast()[...]),
           item["kind"] == .string(kind) { value = item["value"] }
        guard case let .array(values)? = value else {
            return ""
        }
        if kind == "bool" {
            return values.first?.doubleValue == 1 ? "true" : "false"
        }
        return values.map(\.stringValue).joined(separator: ", ")
    }

    static func write(_ text: String, field: EditorComponentField, to payload: inout EditorComponentPayload) {
        switch field.shaderRole {
        case let .path(camera):
            if text.isEmpty {
                payload["shader"] = nil
                return
            }
            guard text.hasPrefix("@res://"), !text.split(separator: "/").contains(".."), !text.contains("\\"),
                  !text.dropFirst(7).contains(":"),
                  text.hasSuffix(camera ? ".cameraeffect" : ".canvasmaterial"),
                  text != reference(payload), payload["graphMaterial"] == nil || payload["graphMaterial"] == .null else {
                return
            }
            payload["shader"] = .object(["path": .string(text), "values": .object([:])])
        case .reset:
            guard case var .object(shader)? = payload["shader"] else {
                return
            }
            shader["values"] = .object([:])
            payload["shader"] = .object(shader)
        case .parameter:
            try? writeChecked(text, field: field, to: &payload)
        case nil: break
        }
    }

    static func writeChecked(_ text: String, field: EditorComponentField, to payload: inout EditorComponentPayload) throws {
        let error = CanvasError.invalidParameter(field.label)
        guard case let .parameter(kind, bounds, count) = field.shaderRole,
              case var .object(shader)? = payload["shader"], case var .object(overrides)? = shader["values"] else { throw error }
        let values: [Float]
        if kind == "bool" {
            guard ["true", "false"].contains(text) else { throw error }
            values = [text == "true" ? 1 : 0]
        } else {
            let parts = text.split { $0 == "," || $0.isWhitespace }
            guard parts.count == count else { throw error }
            values = parts.compactMap { Float($0) }
        }
        guard valid(values, kind: kind, bounds: bounds, count: count) else { throw error }
        let value = array(values)
        overrides[field.valuePath[2]] = value == field.defaultValue ? nil : .object(["kind": .string(kind), "value": value])
        shader["values"] = .object(overrides)
        payload["shader"] = .object(shader)
    }

    private static func valid(_ values: [Float], kind: String, bounds: [Float], count: Int) -> Bool {
        guard values.count == count, values.allSatisfy(\.isFinite), let first = values.first else {
            return false
        }
        if kind == "int", first.rounded() != first || abs(first) > 16_777_216 {
            return false
        }
        if kind == "bool", first != 0 && first != 1 {
            return false
        }
        return bounds.isEmpty || (bounds.count == 2 && first >= bounds[0] && first <= bounds[1])
    }

    private static func decoded(_ item: EditorSceneValue, name: String, program: CanvasProgram) -> [Float]? {
        guard case let .object(entry) = item, case let .array(array)? = entry["value"],
              let uniform = program.uniforms.first(where: { $0.name == name }),
              entry["kind"] == .string(uniform.kind), array.count == uniform.values.count else {
            return nil
        }
        let values = array.compactMap { $0.doubleValue.map { Float($0) } }
        return valid(values, kind: uniform.kind, bounds: uniform.bounds, count: uniform.values.count) ? values : nil
    }

    static func incompatible(in model: EditorSceneModel, reference: String, program: CanvasProgram) -> [String] {
        var names = Set<String>()
        for entity in model.entities {
            for payload in entity.components.values where self.reference(payload) == reference {
                guard case let .object(shader)? = payload["shader"], case let .object(values)? = shader["values"] else { continue }
                for (name, value) in values where decoded(value, name: name, program: program) == nil {
                    names.insert(name)
                }
            }
        }
        return names.sorted()
    }

    static func resetIncompatible(in model: inout EditorSceneModel, reference: String, program: CanvasProgram) {
        for index in model.entities.indices {
            for (type, payload) in model.entities[index].components where self.reference(payload) == reference {
                guard case var .object(shader)? = payload["shader"], case let .object(values)? = shader["values"] else { continue }
                shader["values"] = .object(values.filter { decoded($0.value, name: $0.key, program: program) != nil })
                model.entities[index].components[type]?["shader"] = .object(shader)
            }
        }
    }
}

extension EditorShaderFields {
    @MainActor
    static func parameters(in payload: EditorComponentPayload, root: URL?, camera: Bool) -> [EditorComponentField] {
        guard let reference = reference(payload) else {
            return []
        }
        do {
            // Only saved uniforms can be written to a persisted scene.
            let data = try EditorShaderPreview.read(reference, root: root, preview: false)
            let program = try camera ? CameraPostEffect(data: data).artifact.program : ImportedCanvasMaterial(data: data).artifact.program
            return [reset] + program.uniforms.map(parameter)
        } catch {
            var warning = EditorComponentField(key: "shaderWarning", label: "Shader", kind: .readOnly, isEditable: false)
            warning.defaultValue = .string(L10n.text("Missing or invalid shader. Reimport the source."))
            return [warning]
        }
    }

    static func apply(
        _ component: any Component, payload: EditorComponentPayload, root: URL?, preview: Bool
    ) throws -> any Component {
        guard component is Sprite || component is Camera, let reference = reference(payload) else {
            return component
        }
        guard case let .object(shader)? = payload["shader"], case let .object(values)? = shader["values"] else { throw CanvasError.invalidArtifact }
        let data = try EditorShaderPreview.read(reference, root: root, preview: preview)
        func applyValues(to program: CanvasProgram, setter: ([Float], String) throws -> Void) throws {
            for (name, item) in values {
                guard let value = decoded(item, name: name, program: program) else {
                    if preview { continue }
                    throw CanvasError.invalidParameter(name)
                }
                try setter(value, name)
            }
        }
        if var sprite = component as? Sprite, reference.hasSuffix(".canvasmaterial") {
            let material = try ImportedCanvasMaterial(data: data)
            try applyValues(to: material.artifact.program, setter: material.setValue)
            try sprite.setCanvasMaterial(material)
            return sprite
        }
        if var camera = component as? Camera, reference.hasSuffix(".cameraeffect") {
            let effect = try CameraPostEffect(data: data)
            try applyValues(to: effect.artifact.program, setter: effect.setValue)
            try camera.setPostEffect(effect)
            return camera
        }
        throw CanvasError.invalidArtifact
    }
}

#if os(macOS) || os(Windows) || os(Linux)
/// Prepare every replacement before writing. Keep the workbench unchanged until
/// the bake and all confirmed scene changes are safely on disk.
@MainActor
struct EditorShaderSceneChange {
    let file: URL
    let original: Data
    let updated: EditorSceneDocument

    static func prepare(_ scenes: [EditorSceneDocument], reference: String, program: CanvasProgram) throws -> [Self] {
        try scenes.compactMap { scene in
            guard let before = scene.sceneModel,
                  !EditorShaderFields.incompatible(in: before, reference: reference, program: program).isEmpty else {
                return nil
            }
            guard let path = scene.absolutePath, let saved = scene.lastSavedContent,
                  !scene.isDirty, !scene.isReadOnly, saved == scene.content else {
                throw conflict(scene.title)
            }
            let file = URL(fileURLWithPath: path)
            let original = Data(saved.utf8)
            guard try contents(file) == original else { throw conflict(scene.title) }
            var model = before
            EditorShaderFields.resetIncompatible(in: &model, reference: reference, program: program)
            var replacement = scene
            replacement.content = try model.encodedYAML(updatingEntitiesFrom: before, in: saved)
            replacement.lastSavedContent = replacement.content
            replacement.sceneModel = model
            replacement.errorMessage = nil
            replacement.statusMessage = L10n.tr("Reset shader parameters")
            return Self(file: file, original: original, updated: replacement)
        }
    }

    private static func conflict(_ name: String) -> EditorShaderImporter.Failure {
        .compiler(L10n.tr("Scene changed. Reimport to review shader overrides.") + " · " + name)
    }

    private static func contents(_ file: URL) throws -> Data {
        guard try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else { throw conflict(file.lastPathComponent) }
        return try EditorShaderImporter.boundedRead(file, limit: 128 * 1_024 * 1_024)
    }

    static func commit(_ changes: [Self], publish: () throws -> Void) throws {
        var written: [Self] = []
        do {
            for change in changes {
                guard try contents(change.file) == change.original else { throw conflict(change.updated.title) }
                try Data(change.updated.content.utf8).write(to: change.file, options: .atomic)
                written.append(change)
            }
            try publish()
        } catch {
            var conflicts: [String] = []
            for change in written.reversed() {
                do {
                    guard try contents(change.file) == Data(change.updated.content.utf8) else { throw conflict(change.updated.title) }
                    try change.original.write(to: change.file, options: .atomic)
                } catch {
                    conflicts.append(change.updated.title)
                }
            }
            if !conflicts.isEmpty {
                throw EditorShaderImporter.Failure.compiler(L10n.tr("Check scenes that could not be restored") + " · " + conflicts.joined(separator: ", "))
            }
            throw error
        }
    }
}
#endif
