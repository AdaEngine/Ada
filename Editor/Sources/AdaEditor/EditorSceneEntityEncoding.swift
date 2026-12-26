import Foundation
import Yams

extension EditorSceneModel {
    private static let largeSceneThreshold = 128 * 1024

    /// Reuse the original blocks for unchanged entities in large, flat block-style YAML files.
    func encodedYAML(updatingEntitiesFrom previous: Self, in source: String) throws -> String {
        if let json = encodedAsJSONIfNeeded(for: source) {
            return json
        }
        guard source.utf8.count >= Self.largeSceneThreshold,
              format == previous.format, schemaVersion == previous.schemaVersion,
              engineVersion == previous.engineVersion, scene == previous.scene,
              let original = EditorSceneYAMLSections(source), original.hasStandardHeader, original.blocks.count == previous.entities.count else {
            return try encodedYAML()
        }
        var indices: [String: Int] = [:]
        indices.reserveCapacity(previous.entities.count)
        for (index, entity) in previous.entities.enumerated() {
            guard original.matches(entity.id, at: index), indices.updateValue(index, forKey: entity.id) == nil else {
                return try encodedYAML()
            }
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(original.bytes.count)
        bytes.append(contentsOf: original.bytes[original.header.dropLast(original.lineBreak.utf8.count)])
        if entities.isEmpty {
            bytes.append(contentsOf: " []\(original.lineBreak)".utf8)
        } else {
            bytes.append(contentsOf: original.lineBreak.utf8)
        }
        let encoder = YAMLEncoder()
        for entity in entities {
            if let index = indices[entity.id], previous.entities[index] == entity {
                bytes.append(contentsOf: original.bytes[original.blocks[index]])
                if bytes.last != 0x0a { bytes.append(contentsOf: original.lineBreak.utf8) }
            } else {
                bytes.append(contentsOf: try original.matchingLineBreaks(encoder.encode([entity])).utf8)
            }
        }
        if animations != nil || cinematics != nil || editor != nil {
            let tail = try encoder.encode(SceneEntityYAMLTail(animations: animations, cinematics: cinematics, editor: editor))
            bytes.append(contentsOf: original.matchingLineBreaks(tail).utf8)
        }
        guard let content = String(bytes: bytes, encoding: .utf8) else {
            return try encodedYAML()
        }
        return content
    }

    /// A viewport gesture changes one entity in the same document. Reuse its
    /// validated neighbors, including comments and the complete editor suffix.
    func encodedYAML(updatingTransformOf id: String, in source: String) throws -> String {
        if let json = encodedAsJSONIfNeeded(for: source) {
            return json
        }
        let encoder = YAMLEncoder()
        // Yams' scientific formatter can round a Float converted to Double.
        encoder.options.floatingPointNumberFormatStrategy = .decimal
        guard source.utf8.count >= Self.largeSceneThreshold,
              let original = EditorSceneYAMLSections(source), original.hasStandardHeader, original.blocks.count == entities.count,
              let index = entities.firstIndex(where: { $0.id == id }), original.matches(id, at: index) else {
            return try encoder.encode(self)
        }
        let replacement = try encoder.encode([entities[index]])
        guard let content = original.replacingBlock(at: index, with: replacement) else {
            return try encoder.encode(self)
        }
        return content
    }

    func encodedAsJSONIfNeeded(for source: String) -> String? {
        // Generated scenes may be JSON. Retain that representation instead of building a YAML node tree.
        let start = source.firstIndex { !$0.isWhitespace && $0 != "\u{FEFF}" }
        guard let start, source[start] == "{", source[source.index(after: start)...].first(where: { !$0.isWhitespace }) == "\"" else {
            return nil
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // JSON collapses distinctions such as an integral Double and an Int.
        guard let data = try? encoder.encode(self), let content = String(bytes: data, encoding: .utf8),
              (try? Self.decode(from: content)) == self else {
            return nil
        }
        return content
    }
}

private struct SceneEntityYAMLTail: Encodable {
    let animations: [EditorAnimationClip]?
    let cinematics: [EditorCinematicSequence]?
    let editor: EditorSceneState?
}

private extension EditorSceneYAMLSections {
    var hasStandardHeader: Bool {
        guard let prefix = String(bytes: bytes[header], encoding: .utf8),
              let mapping = try? Yams.compose(yaml: prefix)?.mapping else {
            return false
        }
        let allowed = ["format", "schemaVersion", "engineVersion", "scene", "entities"]
        return mapping["entities"] != nil && mapping.keys.allSatisfy { allowed.contains($0.string ?? "") }
    }
}
