import AdaEngine
import AdaUtils
import Foundation

enum EditorSceneHierarchyCSGKind: Equatable, Sendable {
    case group
    case operand(CSGShape)

    init?(entity: EditorSceneEntity) {
        if entity.components[EditorCSGScene.groupType] != nil {
            self = .group
        } else if entity.components[EditorCSGScene.boxType] != nil, let shape = EditorCSGScene.shape(of: entity) {
            self = .operand(shape)
        } else {
            return nil
        }
    }
}

enum EditorSceneHierarchyColor: String, CaseIterable, Sendable {
    case red, orange, yellow, green, blue, purple

    var localizationKey: String {
        switch self {
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        case .blue: "Blue"
        case .purple: "Purple"
        }
    }
}

struct EditorSceneHierarchyItem: Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var level: Int
    var isEnabled: Bool
    var isSelected: Bool
    var isExpanded: Bool
    var hasChildren: Bool
    var csgKind: EditorSceneHierarchyCSGKind?
    var componentNames: [String]
    var resources: [EditorSceneHierarchyResource]
    var prefabSceneReference: String?
    var color: EditorSceneHierarchyColor?
    var matchedComponentLabel: String?
    var isSearchContext: Bool
}

struct EditorSceneHierarchyResource: Equatable, Sendable {
    var componentName: String
    var fieldName: String
    var value: String
}

struct EditorSceneHierarchyComponent: Identifiable {
    let id: String
    let label: String
    let shortName: String
    let searchNames: [String]

    init(typeName: String, aliases: [String] = [], localize: (String) -> String) {
        id = typeName
        shortName = EditorSceneHierarchyModel.shortComponentName(typeName)
        let isDecal = typeName == String(reflecting: Decal3DSource.self)
        let displayName = isDecal ? "Decals" : EditorComponentRegistry.descriptor(named: typeName)?.displayName
        label = displayName.map(localize) ?? shortName
        searchNames = [typeName, shortName, displayName ?? shortName, label] + aliases + (isDecal ? ["Decal", localize("Decal")] : [])
    }

    func matches(_ text: String) -> Bool {
        text.isEmpty || searchNames.contains { $0.localizedStandardContains(text) }
    }
}

enum EditorSceneHierarchyModel {
    private struct SearchMatch {
        var componentLabel: String?
    }

    /// Label-only panels can omit resource discovery, which walks arbitrary component payloads.
    static func visibleItems(
        for model: EditorSceneModel,
        query: String = "",
        componentType: String? = nil,
        includesResources: Bool = true,
        localize: (String) -> String = { $0 }
    ) -> [EditorSceneHierarchyItem] {
        let span = AdaTrace.startSpan("AdaEditor.SceneHierarchy.rows")
        defer { span.end() }
        let entitiesByID = Dictionary(uniqueKeysWithValues: model.entities.map { ($0.id, $0) })
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let isFiltering = !search.isEmpty || componentType != nil
        var includedIDs = Set<String>()
        var directMatches: [String: SearchMatch] = [:]
        if isFiltering {
            let identities = componentIdentities(for: model)
            let requiredType = componentType.flatMap { identities[$0] } ?? componentType
            let matchingComponents = search.isEmpty ? [:] : Dictionary(
                uniqueKeysWithValues: componentChoices(identities: identities, localize: localize)
                    .filter { $0.matches(search) }.map { ($0.id, $0.label) }
            )
            for entity in model.entities {
                let entityTypes = entity.components.keys.lazy.compactMap { identities[$0] }
                if let requiredType, !entityTypes.contains(requiredType) { continue }
                if search.isEmpty || entity.name.localizedStandardContains(search) {
                    directMatches[entity.id] = SearchMatch()
                } else if let type = entityTypes.filter({ matchingComponents[$0] != nil }).min(),
                          let label = matchingComponents[type] {
                    directMatches[entity.id] = SearchMatch(componentLabel: label)
                } else {
                    continue
                }
                var current: EditorSceneEntity? = entity
                while let value = current, includedIDs.insert(value.id).inserted {
                    current = value.parent.flatMap { entitiesByID[$0] }
                }
            }
        }
        let expandedEntityIDs = isFiltering ? includedIDs : Set(model.editor?.expandedEntities ?? [])
        let selectedEntityID = model.editor?.selectedEntity
        let entities = isFiltering ? model.entities.filter { includedIDs.contains($0.id) } : model.entities
        let childrenByParentID = Dictionary(grouping: entities) { entity in
            entity.parent.flatMap { entitiesByID[$0] == nil ? nil : $0 }
        }
        let rootEntities = childrenByParentID[nil] ?? []

        var items: [EditorSceneHierarchyItem] = []
        var visited: Set<String> = []
        for entity in rootEntities {
            append(
                entity,
                level: 0,
                childrenByParentID: childrenByParentID,
                expandedEntityIDs: expandedEntityIDs,
                selectedEntityID: selectedEntityID,
                includesResources: includesResources,
                matches: isFiltering ? directMatches : nil,
                visited: &visited,
                items: &items
            )
        }

        return items
    }

    static func componentChoices(for model: EditorSceneModel, localize: (String) -> String = { $0 }) -> [EditorSceneHierarchyComponent] {
        componentChoices(identities: componentIdentities(for: model), localize: localize).sorted {
            let order = $0.label.localizedStandardCompare($1.label)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    static func shortComponentName(_ componentName: String) -> String {
        componentName.components(separatedBy: ".").last ?? componentName
    }

    private static func componentIdentities(for model: EditorSceneModel) -> [String: String] {
        let typeNames = model.entities.reduce(into: Set<String>()) { $0.formUnion($1.components.keys) }
        return Dictionary(uniqueKeysWithValues: typeNames.map { key in
            let canonicalName = RuntimeTypeRegistry.componentType(named: key).map { String(reflecting: $0) } ?? key
            return (key, canonicalName)
        })
    }

    private static func componentChoices(
        identities: [String: String],
        localize: (String) -> String
    ) -> [EditorSceneHierarchyComponent] {
        Dictionary(grouping: identities, by: \.value).map { typeName, keys in
            EditorSceneHierarchyComponent(typeName: typeName, aliases: keys.map(\.key), localize: localize)
        }
    }
}

extension EditorSceneHierarchyModel {
    private static func append(
        _ entity: EditorSceneEntity,
        level: Int,
        childrenByParentID: [String?: [EditorSceneEntity]],
        expandedEntityIDs: Set<String>,
        selectedEntityID: String?,
        includesResources: Bool,
        matches: [String: SearchMatch]?,
        visited: inout Set<String>,
        items: inout [EditorSceneHierarchyItem]
    ) {
        guard !visited.contains(entity.id) else {
            return
        }

        visited.insert(entity.id)
        let children = childrenByParentID[entity.id] ?? []
        let isExpanded = expandedEntityIDs.contains(entity.id)
        let match = matches?[entity.id]
        items.append(
            EditorSceneHierarchyItem(
                id: entity.id,
                name: entity.name,
                level: level,
                isEnabled: entity.enabled,
                isSelected: entity.id == selectedEntityID,
                isExpanded: isExpanded,
                hasChildren: !children.isEmpty,
                csgKind: EditorSceneHierarchyCSGKind(entity: entity),
                componentNames: entity.components.keys.sorted().map(shortComponentName),
                resources: includesResources ? resources(from: entity) : [],
                prefabSceneReference: entity.prefabSceneReference,
                color: entity.hierarchyColor.flatMap(EditorSceneHierarchyColor.init(rawValue:)),
                matchedComponentLabel: match?.componentLabel,
                isSearchContext: matches != nil && match == nil
            )
        )

        guard isExpanded else {
            return
        }

        for child in children {
            append(
                child,
                level: level + 1,
                childrenByParentID: childrenByParentID,
                expandedEntityIDs: expandedEntityIDs,
                selectedEntityID: selectedEntityID,
                includesResources: includesResources,
                matches: matches,
                visited: &visited,
                items: &items
            )
        }
    }

    private static func resources(from entity: EditorSceneEntity) -> [EditorSceneHierarchyResource] {
        var resources: [EditorSceneHierarchyResource] = []
        var seen: Set<String> = []

        for typeName in entity.components.keys.sorted() {
            guard let payload = entity.components[typeName] else {
                continue
            }

            let componentName = shortComponentName(typeName)
            if let descriptor = EditorComponentRegistry.descriptor(named: typeName) {
                for field in descriptor.fields where field.kind == .assetReference || field.kind == .sceneReference {
                    appendResource(
                        componentName: componentName,
                        fieldName: field.label,
                        value: field.displayValue(in: payload),
                        seen: &seen,
                        resources: &resources
                    )
                }
            }

            appendResources(
                in: payload,
                componentName: componentName,
                resourceKey: false,
                seen: &seen,
                resources: &resources
            )
        }

        return resources
    }

    // Numeric geometry can contain millions of values. Carry only the resource
    // hint and leaf label; constructing a path/index string for every coordinate
    // made mounting the hierarchy block the editor's main actor.
    private enum ResourceFieldName {
        case key(String)
        case index(Int)

        var text: String {
            switch self {
            case let .key(key): key
            case let .index(index): String(index)
            }
        }
    }

    private static func appendResources(
        in payload: EditorComponentPayload,
        componentName: String,
        resourceKey: Bool,
        seen: inout Set<String>,
        resources: inout [EditorSceneHierarchyResource]
    ) {
        for key in payload.keys.sorted() {
            guard let value = payload[key] else { continue }
            switch value {
            case .string, .array, .object: break
            default: continue
            }
            appendResources(
                in: value,
                componentName: componentName,
                fieldName: .key(key),
                resourceKey: resourceKey || keyLooksResourceLike(key),
                seen: &seen,
                resources: &resources
            )
        }
    }

    private static func appendResources(
        in value: EditorSceneValue,
        componentName: String,
        fieldName: ResourceFieldName,
        resourceKey: Bool,
        seen: inout Set<String>,
        resources: inout [EditorSceneHierarchyResource]
    ) {
        switch value {
        case let .string(string):
            guard resourceKey || valueLooksResourceLike(string) else {
                return
            }
            appendResource(
                componentName: componentName,
                fieldName: fieldName.text,
                value: string,
                seen: &seen,
                resources: &resources
            )
        case let .array(values):
            for (index, value) in values.enumerated() {
                switch value {
                case .string, .array, .object: break
                default: continue
                }
                appendResources(
                    in: value,
                    componentName: componentName,
                    fieldName: .index(index),
                    resourceKey: resourceKey,
                    seen: &seen,
                    resources: &resources
                )
            }
        case let .object(values):
            appendResources(
                in: values,
                componentName: componentName,
                resourceKey: resourceKey,
                seen: &seen,
                resources: &resources
            )
        case .bool,
            .double,
            .int,
            .uint,
            .null:
            break
        }
    }

    private static func appendResource(
        componentName: String,
        fieldName: String,
        value: String,
        seen: inout Set<String>,
        resources: inout [EditorSceneHierarchyResource]
    ) {
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedValue.isEmpty else {
            return
        }

        let key = "\(componentName).\(fieldName).\(trimmedValue)".lowercased()
        guard !seen.contains(key) else {
            return
        }

        seen.insert(key)
        resources.append(
            EditorSceneHierarchyResource(
                componentName: componentName,
                fieldName: fieldName,
                value: trimmedValue
            )
        )
    }

    private static let resourceTerms = ["asset", "resource", "texture", "material", "mesh", "audio", "path", "file", "url"]

    private static func keyLooksResourceLike(_ key: String) -> Bool {
        let lowercased = key.lowercased()
        return resourceTerms.contains { lowercased.contains($0) }
    }

    private static func valueLooksResourceLike(_ value: String) -> Bool {
        let lowercasedValue = value.lowercased()
        let resourceExtensions = [
            ".ascn", ".atlas", ".dae", ".fbx", ".glb", ".gltf", ".jpg", ".jpeg", ".json", ".material", ".mp3", ".obj", ".png", ".scene", ".scn",
            ".shader", ".wav", ".yaml", ".yml",
        ]
        return lowercasedValue.hasPrefix("assets/")
            || lowercasedValue.hasPrefix("res://")
            || resourceExtensions.contains { lowercasedValue.hasSuffix($0) }
    }
}
